/*  bin/run-program.sh loads this file before main.pl. As main.pl loads, it
    rewrites each goal of main.pl so that, when it runs, it sends the goal's
    line to the caller, and after it succeeds, the variables it bound.

    A goal G on line 7 becomes

        trace_lines:line(7, Names, Free), G, trace_lines:bound(7, Free)

    where Names pairs each named variable of G with its name.
*/

:- module(trace_lines, []).

line_limit(10000).
value_limit(100).

:- dynamic calls/1, stopped/0, wrapped/3, text_cache/2.

start :-
    getenv('INTEROP_CALLS', Path),
    Path \== '',
    !,
    open(Path, append, Calls, [encoding(utf8)]),
    assertz(calls(Calls)),
    nb_setval(trace_lines_count, 0),
    nb_setval(trace_lines_last, none).
start.

:- initialization(start, now).

send(Name, Fields) :-
    calls(Calls),
    !,
    maplist(escape, Fields, Escaped),
    atomic_list_concat([Name|Escaped], '\t', Line),
    format(Calls, "@~w~n", [Line]),
    flush_output(Calls).
send(_, _).

escape(Field, Escaped) :-
    format(string(Text), "~w", [Field]),
    foldl(replace, ["\\"-"\\\\", "\t"-"\\t", "\n"-"\\n", "\r"-"\\r"], Text, Escaped).

replace(From-To, Text, Replaced) :-
    split_string(Text, From, "", Parts),
    atomic_list_concat(Parts, To, Replaced).

%   line(+Line, +Names, -Free)
%
%   The goal on Line is about to run. Free is the part of Names that it
%   may bind. Two goals in a row on one line are one run of it.
:- public line/3.
line(_, _, []) :-
    (   stopped
    ;   \+ calls(_)
    ),
    !.
line(Line, Names, Free) :-
    include(unbound, Names, Free),
    nb_getval(trace_lines_last, Last),
    (   Last == Line
    ->  true
    ;   nb_getval(trace_lines_count, Count0),
        Count is Count0 + 1,
        nb_setval(trace_lines_count, Count),
        line_limit(Limit),
        (   Count > Limit
        ->  assertz(stopped),
            send(lines_stopped, [Line])
        ;   nb_setval(trace_lines_last, Line),
            send(line_started, [Line])
        )
    ).

unbound(_-Var) :-
    var(Var).

%   bound(+Line, +Free)
%
%   The goal on Line has succeeded, and these variables were free before it.
:- public bound/2.
bound(Line, Free) :-
    include(bound_now, Free, Bound),
    forall(member(Name-Value, Bound), send_value(Line, Name, Value)).

bound_now(_-Var) :-
    nonvar(Var).

%   entered(+Line, +Names)
%
%   A clause whose head is on Line has started. Its arguments are sent as
%   the head set them.
:- public entered/2.
entered(_, _) :-
    stopped,
    !.
entered(Line, Names) :-
    forall(( member(Name-Value, Names), nonvar(Value) ), send_value(Line, Name, Value)).

send_value(Line, Name, Value) :-
    \+ stopped,
    !,
    format(string(Text), "~W", [Value, [quoted(true), portray(true), max_depth(10)]]),
    value_limit(Limit),
    (   string_length(Text, Length), Length > Limit
    ->  sub_string(Text, 0, Limit, _, Shown)
    ;   Shown = Text
    ),
    % A line that changes a variable after another line has run, as a line
    % does when a call on it returns, has started again.
    (   nb_getval(trace_lines_last, Line)
    ->  true
    ;   nb_setval(trace_lines_last, none)
    ),
    send(variable_changed, [Line, Name, Shown]).
send_value(_, _, _).

%   The rewriting.

main_file(File) :-
    file_base_name(File, 'main.pl').

loading_main(File) :-
    calls(_),
    prolog_load_context(source, File),
    main_file(File).

% A clause gets a goal at the start of its body that sends its arguments.
:- multifile user:term_expansion/4.
:- dynamic user:term_expansion/4.

user:term_expansion((Head :- Body), Layout,
                    (Head :- (trace_lines:entered(Line, Names), Body)), NewLayout) :-
    loading_main(File),
    nonvar(Layout),
    Layout = term_position(From, To, NeckFrom, NeckTo, [HeadLayout, BodyLayout]),
    nonvar(BodyLayout),
    arg(1, BodyLayout, BodyFrom),
    integer(BodyFrom),
    \+ wrapped(File, entered, From),
    assertz(wrapped(File, entered, From)),
    source_text(File, Text),
    names(Head, HeadLayout, Text, Names),
    Names \== [],
    offset_line(Text, From, Line),
    arg(2, BodyLayout, BodyTo),
    NewLayout = term_position(From, To, NeckFrom, NeckTo,
                              [HeadLayout, term_position(BodyFrom, BodyTo, BodyFrom, BodyFrom, [_, BodyLayout])]).

% Each goal that isn't a control structure is wrapped once, which the
% position of the goal in main.pl records.
:- multifile user:goal_expansion/4.
:- dynamic user:goal_expansion/4.

user:goal_expansion(Goal, Layout,
                    (trace_lines:line(Line, Names, Free), Expanded, trace_lines:bound(Line, Free)),
                    term_position(From, To, From, From, [_, term_position(From, To, From, From, [ExpandedLayout, _])])) :-
    callable(Goal),
    \+ control(Goal),
    loading_main(File),
    nonvar(Layout),
    arg(1, Layout, From),
    arg(2, Layout, To),
    integer(From),
    \+ wrapped(File, goal, From-To),
    assertz(wrapped(File, goal, From-To)),
    source_text(File, Text),
    names(Goal, Layout, Text, Names),
    offset_line(Text, From, Line),
    % Prolog doesn't expand a goal again once it is inside its own
    % expansion, so the other expansions, such as the interop layer's for a
    % world call, are made here.
    expand_goal(Goal, Layout, Expanded, ExpandedLayout).

control((_, _)).
control((_ ; _)).
control((_ -> _)).
control((_ *-> _)).
control(\+ _).
control(!).
control(trace_lines:_).

%   names(+Term, +Layout, +Text, -Names)
%
%   Pairs each variable in Term with its name in the source text, which the
%   layout locates. Variables whose names start with _ are left out.
names(Term, Layout, Text, Names) :-
    phrase(term_names(Term, Layout, Text), Found),
    list_to_set(Found, Names).

term_names(Var, From-To, Text) -->
    { var(Var), integer(From) },
    !,
    { Length is To - From,
      sub_string(Text, From, Length, _, Name)
    },
    (   { sub_string(Name, 0, 1, _, "_") }
    ->  []
    ;   { atom_string(Atom, Name) },
        [Atom-Var]
    ).
term_names(Term, parentheses_term_position(_, _, Inner), Text) -->
    !,
    term_names(Term, Inner, Text).
term_names(Term, term_position(_, _, _, _, Layouts), Text) -->
    { compound(Term), compound_name_arguments(Term, _, Args), same_length(Args, Layouts) },
    !,
    args_names(Args, Layouts, Text).
term_names(Term, brace_term_position(_, _, Layout), Text) -->
    { Term = {Inner} },
    !,
    term_names(Inner, Layout, Text).
term_names(Term, list_position(_, _, Layouts, TailLayout), Text) -->
    !,
    list_names(Term, Layouts, TailLayout, Text).
term_names(_, _, _) -->
    [].

args_names([], [], _) --> [].
args_names([Arg|Args], [Layout|Layouts], Text) -->
    term_names(Arg, Layout, Text),
    args_names(Args, Layouts, Text).

list_names(_, [], none, _) -->
    !.
list_names(Tail, [], TailLayout, Text) -->
    !,
    term_names(Tail, TailLayout, Text).
list_names(List, [Layout|Layouts], TailLayout, Text) -->
    { nonvar(List), List = [Head|Tail] },
    !,
    term_names(Head, Layout, Text),
    list_names(Tail, Layouts, TailLayout, Text).
list_names(_, _, _, _) -->
    [].

offset_line(Text, Offset, Line) :-
    sub_string(Text, 0, Offset, _, Before),
    split_string(Before, "\n", "", Lines),
    length(Lines, Line).

source_text(File, Text) :-
    text_cache(File, Text),
    !.
source_text(File, Text) :-
    read_file_to_string(File, Text, [encoding(utf8)]),
    assertz(text_cache(File, Text)).
