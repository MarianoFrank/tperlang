-module(suma).
-export([sumar/0]).

sumar() ->
    receive
        {From,A, B, 1} ->
            From ! {A - B};

        {From,A, B, 0} ->
             From ! {A + B}
    end.
