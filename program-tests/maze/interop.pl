:- module(interop, [exec/3]).

% With this library loaded, an error that nothing catches prints the
% line of main.pl it came from.
:- use_module(library(prolog_stack)).

:- multifile world/1.
:- dynamic world/1.

:- initialization(start).

start :-
    getenv('INTEROP_CALLS', CallsPath),
    getenv('INTEROP_REPLIES', RepliesPath),
    open(CallsPath, write, Calls, [alias(interop_calls), encoding(utf8)]),
    % Without bom(false), Prolog waits here for the pipe's first bytes.
    open(RepliesPath, read, Replies,
         [alias(interop_replies), encoding(utf8), bom(false)]),
    format(Calls, "program_started\t0~n", []),
    flush_output(Calls),
    read_line_to_string(Replies, _),
    nb_setval(interop_line, 0),
    nb_setval(interop_stopped, no).

%!  exec(+Name, +Args, -Reply) is det.
%
%   Sends one call to the world and waits for its reply. The call has
%   happened once this succeeds, and backtracking over it neither
%   undoes it nor makes it again.
exec(Name, Args, Reply) :-
    stop_again_if_stopped,
    caller_line(Line),
    atomic_list_concat([Name, Line|Args], '\t', Call),
    format(interop_calls, "~w~n", [Call]),
    flush_output(interop_calls),
    read_line_to_string(interop_replies, Answer),
    (   Answer == end_of_file
    ->  stop(1)
    ;   true
    ),
    (   sub_string(Answer, Before, 1, After, "\t")
    ->  sub_string(Answer, 0, Before, _, Status),
        sub_string(Answer, _, After, 0, Value)
    ;   Status = Answer,
        Value = ""
    ),
    (   Status == "ok"
    ->  Reply = Value
    ;   Status == "done"
    ->  stop(0)
    ;   stop(1)
    ).

stop(Status) :-
    nb_setval(interop_stopped, Status),
    flush_output(user_output),
    flush_output(user_error),
    halt(Status).

% halt/1 unwinds the stack, and a catch/3 that catches everything runs
% its recovery goal on the way out. A world call made from there stops
% the program again with the same exit code.
stop_again_if_stopped :-
    nb_getval(interop_stopped, Status),
    (   integer(Status)
    ->  halt(Status)
    ;   true
    ).

% at/2 is what a world call in main.pl is rewritten to when the file
% loads, so the call arrives here with the line it was written on.
:- public at/2.
at(Line, Goal) :-
    nb_setval(interop_line, Line),
    call(Goal).

caller_line(Line) :-
    nb_getval(interop_line, Known),
    nb_setval(interop_line, 0),
    (   Known > 0
    ->  Line = Known
    ;   prolog_current_frame(Frame),
        clause_line(Frame, Line)
    ->  true
    ;   Line = 0
    ).

% A call made through call/N or a closure was never rewritten, so it
% reports the first line of the nearest clause of main.pl on the stack.
clause_line(Frame, Line) :-
    prolog_frame_attribute(Frame, parent, Parent),
    (   prolog_frame_attribute(Parent, clause, Clause),
        clause_property(Clause, file(File)),
        main_file(File),
        clause_property(Clause, line_count(Line))
    ->  true
    ;   clause_line(Parent, Line)
    ).

main_file(File) :-
    file_base_name(File, 'main.pl').

:- multifile user:goal_expansion/4.
:- dynamic user:goal_expansion/4.

user:goal_expansion(Goal, Position, interop:at(Line, Module:Goal), Position) :-
    callable(Goal),
    prolog_load_context(source, File),
    main_file(File),
    prolog_load_context(module, Module),
    world_function(Module, Goal),
    goal_line(File, Position, Line).

% The list of exports is checked first, because asking where an
% undefined predicate comes from makes Prolog go and look for a library
% that has it.
world_function(Module, Goal) :-
    functor(Goal, Name, Arity),
    world(World),
    module_property(World, exports(Exports)),
    memberchk(Name/Arity, Exports),
    predicate_property(Module:Goal, imported_from(World)),
    !.

goal_line(File, Position, Line) :-
    nonvar(Position),
    arg(1, Position, Offset),
    integer(Offset),
    !,
    source_text(File, Text),
    sub_string(Text, 0, Offset, _, Before),
    split_string(Before, "\n", "", Lines),
    length(Lines, Line).
goal_line(_, _, Line) :-
    prolog_load_context(term_position, Start),
    stream_position_data(line_count, Start, Line).

:- dynamic source_text_cache/2.

source_text(File, Text) :-
    source_text_cache(File, Text),
    !.
source_text(File, Text) :-
    read_file_to_string(File, Text, [encoding(utf8)]),
    assertz(source_text_cache(File, Text)).
