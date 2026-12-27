/*  bin/run-program.sh loads this file before main.pl. As main.pl loads, it
    rewrites each goal of main.pl that prints to the program's output, such
    as format/2 or writeln/1, so that the text goes to the caller with the
    goal's line, in place of the program's output.

    format("~w~n", [X]) on line 7 becomes

        stdout_per_line:emit(7, format("~w~n", [X]))
*/

:- module(stdout_per_line, []).

:- dynamic calls/1, text_cache/2.

start :-
    getenv('INTEROP_CALLS', Path),
    Path \== '',
    !,
    open(Path, append, Calls, [encoding(utf8)]),
    assertz(calls(Calls)).
start.

:- initialization(start, now).

%   emit(+Line, :Goal)
%
%   Runs Goal, which prints to the current output, and sends what it
%   printed as one event.
:- public emit/2.
:- meta_predicate emit(+, 0).
emit(Line, Goal) :-
    with_output_to(string(Text), Goal),
    (   Text == ""
    ->  true
    ;   calls(Calls)
    ->  foldl(replace, ["\\"-"\\\\", "\t"-"\\t", "\n"-"\\n", "\r"-"\\r"], Text, Escaped),
        format(Calls, "@stdout_written\t~w\t~w~n", [Line, Escaped]),
        flush_output(Calls)
    ;   write(Text)
    ).

replace(From-To, Text, Replaced) :-
    split_string(Text, From, "", Parts),
    atomic_list_concat(Parts, To, Replaced).

% The goals that print to the current output.
printing(write(_)).
printing(print(_)).
printing(writeln(_)).
printing(writeq(_)).
printing(write_canonical(_)).
printing(write_term(_, _)).
printing(nl).
printing(tab(_)).
printing(put_char(_)).
printing(format(_)).
printing(format(_, _)).
printing(portray_clause(_)).

% The goals that name the program's output as their stream, with the goal
% that prints the same to the current output.
to_output(write(user_output, X), write(X)).
to_output(print(user_output, X), print(X)).
to_output(writeln(user_output, X), writeln(X)).
to_output(writeq(user_output, X), writeq(X)).
to_output(write_canonical(user_output, X), write_canonical(X)).
to_output(write_term(user_output, X, O), write_term(X, O)).
to_output(nl(user_output), nl).
to_output(tab(user_output, N), tab(N)).
to_output(put_char(user_output, C), put_char(C)).
to_output(format(user_output, F, A), format(F, A)).

:- multifile user:goal_expansion/4.
:- dynamic user:goal_expansion/4.

user:goal_expansion(Goal, Layout, stdout_per_line:emit(Line, Printing),
                    term_position(From, To, From, From,
                                  [From-From, term_position(From, To, From, From, [From-From, PrintingLayout])])) :-
    calls(_),
    callable(Goal),
    (   printing(Goal)
    ->  Printing = Goal,
        PrintingLayout = Layout
    ;   to_output(Goal, Printing)
    ),
    prolog_load_context(source, File),
    file_base_name(File, 'main.pl'),
    nonvar(Layout),
    arg(1, Layout, From),
    arg(2, Layout, To),
    integer(From),
    source_text(File, Text),
    sub_string(Text, 0, From, _, Before),
    split_string(Before, "\n", "", Lines),
    length(Lines, Line).

source_text(File, Text) :-
    text_cache(File, Text),
    !.
source_text(File, Text) :-
    read_file_to_string(File, Text, [encoding(utf8)]),
    assertz(text_cache(File, Text)).
