:- module(maze, [move/0, turn_left/0, turn_right/0, can_move/0]).
:- use_module(interop).

interop:world(maze).

move :-
    interop:exec(move, [], _).

turn_left :-
    interop:exec(turn_left, [], _).

turn_right :-
    interop:exec(turn_right, [], _).

can_move :-
    interop:exec(can_move, [], "true").
