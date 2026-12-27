:- use_module(maze).

boom(N) :-
    move,
    X is N / 0,
    writeln(X).

main :-
    boom(3).
