-module(counter).
-export([new/0, inc/1, value/1, stop/1, loop/1]). 

% Inicia el contador con un valor inicial de 0
new() -> 
    spawn(fun() -> loop(0) end). 

% Envía el mensaje para incrementar
inc(Counter) -> 
    Counter ! increment.

% Solicita el valor y espera la respuesta del proceso (Síncrono)
value(Counter) -> 
    Counter ! {self(), value},
    receive
        {counter_value, Val} -> Val
    after 5000 ->
        timeout
    end.

% Detiene el proceso
stop(Counter) -> 
    Counter ! stop.

% Bucle que mantiene el estado del contador
loop(Val) -> 
    receive
        increment -> 
            loop(Val + 1);

        {From, value} -> 
            From ! {counter_value, Val}, 
            loop(Val);

        stop -> 
            ok
    end.
