-module(prueba).
-export([print/1]).

print(Msg) ->
    io:format("hola ~p~n", [Msg]).