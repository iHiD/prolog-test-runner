/*  bin/run-program.sh loads this file before main.pl. It sends a syntax
    error in main.pl, and an error that nothing catches, to the caller as
    data. Prolog still prints each error as before.
*/

:- module(report_errors, []).

:- dynamic calls/1.

start :-
    getenv('INTEROP_CALLS', Path),
    Path \== '',
    !,
    open(Path, append, Calls, [encoding(utf8)]),
    assertz(calls(Calls)).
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

% SWI-Prolog has a library named main.pl too, so the file is the one in the
% program's folder.
main_file(File) :-
    atom(File),
    working_directory(Folder, Folder),
    atom_concat(Folder, 'main.pl', File).

% Prolog prints each error as a message, and this hook sees it first. It
% fails, so Prolog still prints it.
:- multifile user:message_hook/3.

user:message_hook(Message, error, Lines) :-
    calls(_),
    catch(report(Message, Lines), _, true),
    fail.

report(error(syntax_error(What), file(File, Line, LinePos, _)), Lines) :-
    main_file(File),
    !,
    message_text(error(syntax_error(What), _), Text),
    Column is LinePos + 1,
    raw(Lines, Raw),
    send(error_raised, [syntax, Line, syntax_error, Text, file, 'main.pl', start_column, Column, raw, Raw]).
report(init_goal_failed(Error, _), Lines) :-
    !,
    (   Error = error(Formal, _)
    ->  functor(Formal, Type, _),
        message_text(error(Formal, _), Text)
    ;   Type = '',
        format(string(Text), "Unknown message: ~p", [Error])
    ),
    raw(Lines, Raw),
    (   nb_current(report_errors_stack, Stack)
    ->  true
    ;   Stack = []
    ),
    include(main_place, Stack, Places0),
    maplist(place, Places0, Places),
    (   Places = [place(Line, _, Column)|_]
    ->  (   integer(Column)
        ->  Details = [start_column, Column]
        ;   Details = []
        )
    ;   Line = '',
        Details = []
    ),
    append([[runtime, Line, Type, Text, file, 'main.pl'], Details, [raw, Raw]], Fields),
    send(error_raised, Fields),
    forall(member(place(FrameLine, Function, _), Places),
           send(error_frame_added, [FrameLine, 'main.pl', Function])).

message_text(Message, Text) :-
    phrase('$messages':translate_message(Message), Lines),
    with_output_to(string(Text0), print_message_lines(current_output, '', Lines)),
    split_string(Text0, "", "\n", [Text]).

% The text Prolog prints, without the program's folder and without the
% frames of Prolog's own start-up.
raw(Lines, Raw) :-
    with_output_to(string(Text0), print_message_lines(current_output, kind(error), Lines)),
    split_string(Text0, "\n", "", Rows0),
    exclude(startup_frame, Rows0, Rows),
    atomic_list_concat(Rows, '\n', Text1),
    split_string(Text1, "", "\n", [Text2]),
    working_directory(Folder, Folder),
    atomic_list_concat(Parts, Folder, Text2),
    atomic_list_concat(Parts, '', Text3),
    string_codes(Text3, Codes),
    phrase(unnumbered(Unnumbered), Codes),
    string_codes(Raw, Unnumbered).

% Prolog numbers each unbound variable it prints, as _5918, and the numbers
% change from run to run, so each is written as _.
unnumbered([0'_|Rest]) -->
    "_", digit, digits,
    !,
    unnumbered(Rest).
unnumbered([Code|Rest]) -->
    [Code],
    { code_type(Code, csym) },
    !,
    word(Rest).
unnumbered([Code|Rest]) -->
    [Code],
    !,
    unnumbered(Rest).
unnumbered([]) -->
    [].

% The rest of a word, such as foo_12, keeps its digits.
word([Code|Rest]) -->
    [Code],
    { code_type(Code, csym) },
    !,
    word(Rest).
word(Rest) -->
    unnumbered(Rest).

digit --> [Code], { code_type(Code, digit) }.

digits --> digit, !, digits.
digits --> [].

startup_frame(Row) :-
    sub_string(Row, _, _, _, "/boot/init.pl:").

% When an error is raised, this hook keeps the stack, with the clause and
% the place in it for each frame. The stack in the error itself has only the
% line each clause starts on.
:- multifile prolog:prolog_exception_hook/5.
:- dynamic prolog:prolog_exception_hook/5.

prolog:prolog_exception_hook(_, _, Frame, _, _) :-
    calls(_),
    catch(prolog_stack:get_prolog_backtrace(50, Stack, [frame(Frame), clause_references(true)]), _, fail),
    nb_setval(report_errors_stack, Stack),
    fail.

main_place(frame(_, clause(Clause, _), _)) :-
    clause_property(Clause, file(File)),
    main_file(File).

% The place of a frame is the goal its clause was running, which the
% clause's text in main.pl gives. If the text can't be read, it is the line
% the clause starts on, with no column.
place(frame(_, clause(Clause, PC), Goal), place(Line, Function, Column)) :-
    clause_property(Clause, line_count(ClauseLine)),
    clause_property(Clause, file(File)),
    (   Goal = _:Head -> true ; Head = Goal ),
    (   callable(Head) -> functor(Head, Name, Arity), format(atom(Function), "~w/~w", [Name, Arity]) ; Function = '' ),
    (   catch(marked_line(Clause, PC, Marked), _, fail)
    ->  Line = Marked,
        Column = none
    ;   catch(goal_offset(Clause, PC, File, ClauseLine, Offset), _, fail)
    ->  read_file_to_string(File, Text, [encoding(utf8)]),
        sub_string(Text, 0, Offset, _, Before),
        split_string(Before, "\n", "", Lines),
        length(Lines, Line),
        last(Lines, LastLine),
        string_length(LastLine, Length),
        Column is Length + 1
    ;   Line = ClauseLine,
        Column = none
    ).

% program/trace_lines.pl puts a goal trace_lines:line(Line, _, _) in front
% of each goal, which changes the body's shape. The line is then that of the
% last such goal on the path to the goal in the compiled clause.
marked_line(Clause, PC, Line) :-
    integer(PC),
    '$clause_term_position'(Clause, PC, Path),
    clause(Head, Body, Clause),
    marked_line_(Path, (Head :- Body), none, Line),
    integer(Line).

marked_line_([], _, Line, Line) :- !.
marked_line_([N|Path], Term, Line0, Line) :-
    compound(Term),
    (   Term = (trace_lines:line(Marked, _, _), _)
    ->  Line1 = Marked
    ;   Line1 = Line0
    ),
    arg(N, Term, Arg),
    marked_line_(Path, Arg, Line1, Line).

% The clause's body may have been rewritten as main.pl loaded, as the
% interop layer rewrites a world call. Such a rewrite keeps the body's shape,
% so the path to the goal in the compiled clause leads to it in the text.
goal_offset(Clause, PC, File, ClauseLine, Offset) :-
    integer(PC),
    '$clause_term_position'(Clause, PC, Path),
    read_file_to_string(File, Text, [encoding(utf8)]),
    split_string(Text, "\n", "", Lines),
    Skip is ClauseLine - 1,
    length(Before, Skip),
    append(Before, _, Lines),
    foldl(line_length, Before, 0, Base),
    sub_string(Text, Base, _, 0, Rest),
    setup_call_cleanup(
        open_string(Rest, In),
        read_term(In, _, [subterm_positions(Layout), syntax_errors(quiet)]),
        close(In)),
    prolog_stack:find_subgoal(Path, Layout, Found),
    compound(Found),
    arg(1, Found, Start),
    Offset is Base + Start.

line_length(Line, Total0, Total) :-
    string_length(Line, Length),
    Total is Total0 + Length + 1.
