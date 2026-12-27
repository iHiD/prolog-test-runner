:- use_module(maze).

walk(0, 0) :- !.
walk(N, Taken) :-
    move,
    N1 is N - 1,
    walk(N1, Rest),
    Taken is Rest + 1.

main :-
    walk(2, Steps),
    (   can_move
    ->  turn_left
    ;   turn_right
    ),
    format("walked ~w~n", [Steps]).
