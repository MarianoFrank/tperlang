-module(barrera).
-export([start/1, llegar/1]).

% Se desea implementar usando mensajes un proceso barrera para coordinar al menos N threads. 
% La idea es que cada uno de los threads enviará el mensaje y no podrá continuar hasta tanto los 
% restantes threads hagan lo mismo. Se desea que una vez alcanzado el cupo la barrera quede levantada, 
% es decir, que cualquier thread que llegue a la barrera después de los primeros N no se bloquee.

start(N) ->
    spawn(fun() -> esperando(N, []) end).

llegar(Pid) ->
    Pid ! {llegar, self()},
    receive ok -> 
        true
    end.

esperando(N, ListaEspera) ->
    receive
        {llegar, PidCliente} ->
            Lista = ListaEspera ++ [PidCliente],
            if length(Lista) == N ->
                liberar(Lista),
                io:format("Barrera abierta pasaron, volviendo a esperar"),
                esperando(N, []);
            true ->
                esperando(N, Lista)
            end
    end.

liberar([])->
    ok;

liberar(Lista) ->
    hd(Lista) ! ok,
    liberar(tl(Lista)).
