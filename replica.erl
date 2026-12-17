-module(replica).
-export([start/2, stop/1, put/5, 'rem'/4, get/3]).

start(Nombre, Peers) ->
    case whereis(Nombre) of
        undefined ->
            Pid = spawn(fun() -> loop(Nombre, #{}, Peers) end),
            register(Nombre, Pid),
            Pid;
        _ ->
            error(already_started)
    end.

stop(Nombre) ->
    case whereis(Nombre) of
        undefined ->
            ok;
        Pid ->
            Ref = make_ref(),
            Pid ! {stop, self(), Ref},
            receive
                {Ref, ok} -> ok
            after 5000 ->
                ok
            end
    end.

put(Clave, Valor, Ts, Consistencia, Coordinadora) ->
    enviar_pedido(Coordinadora, {put, Clave, Valor, Ts}, Consistencia).

'rem'(Clave, Ts, Consistencia, Coordinadora) ->
    enviar_pedido(Coordinadora, {eliminar, Clave, Ts}, Consistencia).

get(Clave, Consistencia, Coordinadora) ->
    enviar_pedido(Coordinadora, {get, Clave}, Consistencia).

enviar_pedido(Coordinadora, Op, Consistencia) ->
    Ref = make_ref(),
    Coordinadora ! {cliente, Op, Consistencia, self(), Ref},
    receive
        {Ref, Respuesta} -> Respuesta
    end.

loop(Nombre, Dict, Peers) ->
    receive
        {cliente, Op, Consistencia, ClientePid, Ref} ->
            {ResLocal, NewDict} = aplicar_op(Op, Dict),
            Necesarias = requeridas(Consistencia, length(Peers) + 1),
            if
                Necesarias == 1 ->
                    ClientePid ! {Ref, formatear_respuesta(ResLocal)},
                    difundir(Peers, {replicar, Op, none});
                true ->
                    % Un proceso efimero junta los acks para no bloquear la replica coordinadora.
                    ColPid = spawn(fun() ->
                        recolectar(Necesarias - 1, [ResLocal], ClientePid, Ref)
                    end),
                    difundir(Peers, {replicar, Op, ColPid})
            end,
            loop(Nombre, NewDict, Peers);

        {replicar, Op, ColPid} ->
            {Res, NewDict} = aplicar_op(Op, Dict),
            if
                ColPid =/= none -> ColPid ! {ack, Res};
                true -> ok
            end,
            loop(Nombre, NewDict, Peers);

        {stop, From, Ref} ->
            catch unregister(Nombre),
            From ! {Ref, ok}
    end.

recolectar(0, Resultados, ClientePid, Ref) ->
    Mejor = elegir_mejor(Resultados),
    ClientePid ! {Ref, formatear_respuesta(Mejor)};
recolectar(Faltan, Resultados, ClientePid, Ref) ->
    receive
        {ack, Res} ->
            recolectar(Faltan - 1, [Res | Resultados], ClientePid, Ref)
    end.

difundir(Peers, Msg) ->
    lists:foreach(fun(Peer) ->
        case whereis(Peer) of
            undefined -> ok;
            Pid -> Pid ! Msg
        end
    end, Peers).

requeridas(one, _Total) -> 1;
requeridas(quorum, Total) -> (Total div 2) + 1;
requeridas(all, Total) -> Total.

aplicar_op({put, Clave, Valor, Ts}, Dict) ->
    case maps:find(Clave, Dict) of
        error ->
            {{res, ok, Ts}, maps:put(Clave, {activo, Valor, Ts}, Dict)};
        {ok, Entrada} ->
            OldTs = timestamp_de(Entrada),
            if
                Ts > OldTs ->
                    {{res, ok, Ts}, maps:put(Clave, {activo, Valor, Ts}, Dict)};
                true ->
                    {{res, ko, OldTs}, Dict}
            end
    end;

aplicar_op({eliminar, Clave, Ts}, Dict) ->
    case maps:find(Clave, Dict) of
        error ->
            {{res, notfound, Ts}, maps:put(Clave, {eliminado, Ts}, Dict)};
        {ok, {eliminado, OldTs}} when Ts > OldTs ->
            {{res, notfound, Ts}, maps:put(Clave, {eliminado, Ts}, Dict)};
        {ok, {eliminado, OldTs}} ->
            {{res, notfound, OldTs}, Dict};
        {ok, {activo, _Valor, OldTs}} when Ts > OldTs ->
            {{res, ok, Ts}, maps:put(Clave, {eliminado, Ts}, Dict)};
        {ok, {activo, _Valor, OldTs}} ->
            {{res, ko, OldTs}, Dict}
    end;

aplicar_op({get, Clave}, Dict) ->
    case maps:find(Clave, Dict) of
        {ok, {activo, Valor, Ts}} -> {{ok, Valor, Ts}, Dict};
        {ok, {eliminado, Ts}} -> {{ko, Ts}, Dict};
        error -> {notfound, Dict}
    end.

timestamp_de({activo, _Valor, Ts}) -> Ts;
timestamp_de({eliminado, Ts}) -> Ts.

elegir_mejor([Primero | Resto]) ->
    lists:foldl(fun(X, Mejor) ->
        case clave_orden(X) > clave_orden(Mejor) of
            true -> X;
            false -> Mejor
        end
    end, Primero, Resto).

% Ordena por presencia de timestamp, luego valor de timestamp y luego prioridad de estado.
clave_orden(notfound) -> {0, 0, 0};
clave_orden({ko, Ts}) -> {1, Ts, 1};
clave_orden({ok, _Valor, Ts}) -> {1, Ts, 2};
clave_orden({res, notfound, Ts}) -> {1, Ts, 1};
clave_orden({res, ko, Ts}) -> {1, Ts, 2};
clave_orden({res, ok, Ts}) -> {1, Ts, 3}.

formatear_respuesta({res, Estado, _Ts}) -> Estado;
formatear_respuesta(Otro) -> Otro.
