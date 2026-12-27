:- use_module(maze).

say(Word) :-
    format("said ~w~n", [Word]).

main :-
    writeln(first),
    say(hi),
    move,
    write('no line end'), nl,
    format(user_output, "tab\there ~w~n", [2]),
    format(user_error, "to the error output~n", []).
