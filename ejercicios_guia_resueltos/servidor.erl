-module(servidor).
-export([loop/2]).

loop(Suma, Cantidad) ->
    receive
        {From, Numero}->
        
        %io:format("Promedio: ~p\n", [(Numero + Suma)/(Cantidad + 1)]),
        From ! {(Numero + Suma)/(Cantidad + 1)},
        loop(Numero + Suma,Cantidad + 1)
       
    end.


