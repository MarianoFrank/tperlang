-module(ascensor).
-export([new/0, subir/1, bajar/1]).

new() ->
    spawn(fun() -> pb() end).

subir(Ascensor) ->
    Ascensor ! subir.

bajar(Ascensor) ->
    Ascensor ! bajar.

pb() ->
    receive
        subir ->
            io:format("subiendo a P1"),
            p1();
        bajar ->
            io:format("No pude bajar mas"),
            pb()
    end.

p1() ->
     receive
        subir ->
            io:format("subiendo a P2"),
            p2();
        bajar ->
            io:format("bajando a P1"),
            pb()
    end.

p2() ->
     receive
        subir ->
            io:format("No puede subir mas"),
            p2();
        bajar ->
            io:format("bajando a P1"),
            p1()
    end.