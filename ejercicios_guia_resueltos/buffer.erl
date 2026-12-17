-module(buffer).
-export([start/1, obtener/1, poner/2, mostrar/1]).

start(N) ->
    spawn(fun() -> loop(N, []) end).

obtener(Pid) ->
    Pid ! {obtener, self()},
    receive ok ->
        true
    end.

poner(Pid, X) ->
    Pid ! {poner, X, self()},
    receive ok ->
        true
    end.

mostrar(Pid) ->
    Pid ! mostrar. 

loop(N, Buffer) -> %estado intermedio del buffer acotado
    receive
        {poner, X, PidCliente} ->
            PidCliente ! ok,
            BufferAux = Buffer ++ [X],
            if length(BufferAux) > N ->
                io:format("No tiene espacio suficiente para almacenar este elemento ~n"),
                lleno(N, Buffer);
            true->
                loop(N, Buffer ++ [X])
            end;

        {obtener, PidCliente} -> 
            PidCliente ! ok,
            if length(Buffer) - 1 < 0 ->
                io:format("No tiene elementos para retirar ~n"),
                vacio(N,Buffer);
            true->
                io:format("Elemento retirado: ~p ~n", [hd(Buffer)]),
                loop(N, tl(Buffer))
            end;

        mostrar ->
            io:format("~p~n", [Buffer]),
            loop(N, Buffer)
    end.

lleno(N,Buffer) ->
    receive 
    {obtener,PidCliente} ->
        PidCliente ! ok,
        io:format("Elemento retirado: ~p ~n", [hd(Buffer)]),
        loop(N, tl(Buffer));

    mostrar ->
            io:format("Buffer lleno~n"),
            lleno(N, Buffer)
    end.

vacio(N,Buffer) ->
    receive  
        {poner, X,PidCliente} ->
            PidCliente ! ok,
            loop(N, [X]);

        mostrar ->
            io:format("Buffer vacio~n"),
            vacio(N,Buffer)
    end.