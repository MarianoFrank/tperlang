-module(semaforo).
-export([new/0, wait/1, signal/1]).

new() ->
    spawn(fun() -> free() end).

wait(S) ->
    S ! {wait, self()},
    receive
        _ -> true
    end.

signal(S) ->
    S ! signal.

taken() ->
    receive
        signal ->
            io:format("semaforo libre"),
            free()
    end.

free() ->
    receive
        {wait, From} ->
            From ! true,
            taken()
    end.