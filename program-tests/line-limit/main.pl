:- use_module(maze).

count(0) :- !.
count(N) :-
    N1 is N - 1,
    count(N1).

main :-
    count(6000),
    move.
