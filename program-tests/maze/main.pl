:- use_module(maze).

main :-
    move,
    (   can_move
    ->  turn_left
    ;   turn_right
    ),
    writeln(finished).
