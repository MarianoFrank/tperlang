-module(replica).
-export([start/2, stop/1, put/5, 'rem'/4, get/3]).

% Inicia y registra una replica con su diccionario vacio y la lista de pares
start(Nombre, Pares) ->
    Pid = spawn(fun() -> loop(Nombre, #{}, Pares) end),
    register(Nombre, Pid),
    Pid.

% Detiene la replica si esta corriendo; si no existe, no tiene efecto
stop(Nombre) ->
    case whereis(Nombre) of
        undefined ->
            ok;
        Pid ->
            Pid ! {stop, self()},
            receive ok -> ok end
    end.

% Inserta o actualiza una clave segun su timestamp y nivel de consistencia
put(Clave, Valor, Ts, Consistencia, Coordinadora) ->
    pedir(Coordinadora, {put, Clave, Valor, Ts}, Consistencia).

% Elimina logicamente una clave segun su timestamp y nivel de consistencia
'rem'(Clave, Ts, Consistencia, Coordinadora) ->
    pedir(Coordinadora, {eliminar, Clave, Ts}, Consistencia).

% Recupera el valor y timestamp de una clave segun el nivel de consistencia
get(Clave, Consistencia, Coordinadora) ->
    pedir(Coordinadora, {get, Clave}, Consistencia).

% Envia un pedido a la replica coordinadora y espera la respuesta identificada con Ref
pedir(Coordinadora, Op, Consistencia) ->
    Ref = make_ref(),
    Coordinadora ! {cliente, Op, Consistencia, self(), Ref},
    receive
        {Ref, Respuesta} -> Respuesta
    after 6000 ->
        % Timeout mayor al del recolector (5000 ms) como respaldo por si
        % se cayo la propia coordinadora y nadie responde nunca.
        timeout
    end.

% Bucle principal de cada replica; atiende pedidos sin bloquearse esperando acks
loop(Nombre, Dic, Pares) ->
    receive
        {cliente, Op, Consistencia, Cliente, Ref} ->
            {ResLocal, TsLocal, NuevoDic} = aplicar(Op, Dic),
            Necesarias = requeridas(Consistencia, length(Pares) + 1),
            if
                Necesarias == 1 ->
                    Cliente ! {Ref, ResLocal},
                    difundir(Pares, {replicar, Op, none});
                true ->
                    Recolector = spawn(fun() ->
                        recolectar(Necesarias - 1, {ResLocal, TsLocal}, Cliente, Ref)
                    end),
                    difundir(Pares, {replicar, Op, Recolector})
            end,
            loop(Nombre, NuevoDic, Pares);

        {replicar, Op, Recolector} ->
            {Res, Ts, NuevoDic} = aplicar(Op, Dic),
            if
                Recolector =/= none -> Recolector ! {ack, Res, Ts};
                true -> ok
            end,
            loop(Nombre, NuevoDic, Pares);

        {stop, Cliente} ->
            unregister(Nombre),
            Cliente ! ok
    end.

% Proceso efimero que junta los acks necesarios y devuelve la respuesta de mayor timestamp
recolectar(0, {MejorRes, _MejorTs}, Cliente, Ref) ->
    Cliente ! {Ref, MejorRes};
recolectar(Faltan, Mejor, Cliente, Ref) ->
    receive
        {ack, Res, Ts} ->
            recolectar(Faltan - 1, mayor(Mejor, {Res, Ts}), Cliente, Ref)
    after 5000 ->
        % Si alguna replica se cayo y nunca llego el ack, corta la espera
        % para que no quede colgado ni el recolector ni el cliente.
        Cliente ! {Ref, timeout}
    end.

% Reenvia el mensaje de replicacion a los pares que sigan activos
difundir(Pares, Msg) ->
    lists:foreach(fun(Par) ->
        case whereis(Par) of
            undefined -> ok;
            Pid -> Pid ! Msg
        end
    end, Pares).

% Calcula cuantas respuestas requiere cada nivel de consistencia
requeridas(one, _Total) -> 1;
requeridas(quorum, Total) -> (Total div 2) + 1;
requeridas(all, Total) -> Total.

% Aplica una operacion sobre el diccionario local y devuelve {Respuesta, Ts, NuevoDic}
aplicar({put, Clave, Valor, Ts}, Dic) ->
    case maps:find(Clave, Dic) of
        error ->
            {ok, Ts, maps:put(Clave, {activo, Valor, Ts}, Dic)};
        {ok, {activo, _V, TsActual}} when Ts > TsActual ->
            {ok, Ts, maps:put(Clave, {activo, Valor, Ts}, Dic)};
        {ok, {eliminado, TsActual}} when Ts > TsActual ->
            {ok, Ts, maps:put(Clave, {activo, Valor, Ts}, Dic)};
        {ok, {activo, _V, TsActual}} ->
            {ko, TsActual, Dic};
        {ok, {eliminado, TsActual}} ->
            {ko, TsActual, Dic}
    end;

aplicar({eliminar, Clave, Ts}, Dic) ->
    case maps:find(Clave, Dic) of
        error ->
            {notfound, Ts, maps:put(Clave, {eliminado, Ts}, Dic)};
        {ok, {eliminado, TsActual}} when Ts > TsActual ->
            {notfound, Ts, maps:put(Clave, {eliminado, Ts}, Dic)};
        {ok, {eliminado, TsActual}} ->
            {notfound, TsActual, Dic};
        {ok, {activo, _V, TsActual}} when Ts > TsActual ->
            {ok, Ts, maps:put(Clave, {eliminado, Ts}, Dic)};
        {ok, {activo, _V, TsActual}} ->
            {ko, TsActual, Dic}
    end;

aplicar({get, Clave}, Dic) ->
    case maps:find(Clave, Dic) of
        {ok, {activo, Valor, Ts}} -> {{ok, Valor, Ts}, Ts, Dic};
        {ok, {eliminado, Ts}} -> {{ko, Ts}, Ts, Dic};
        error -> {notfound, sin_ts, Dic}
    end.

% Elige el resultado con mayor timestamp; ante empate prioriza ok
mayor({notfound, sin_ts}, Otro) -> Otro;
mayor(Mejor, {notfound, sin_ts}) -> Mejor;
mayor({_Res1, Ts1}, {Res2, Ts2}) when Ts2 > Ts1 -> {Res2, Ts2};
mayor({Res1, Ts}, {ok, Ts}) when Res1 =/= ok -> {ok, Ts};
mayor({{ko, Ts}, Ts}, {{ok, V, Ts}, Ts}) -> {{ok, V, Ts}, Ts};
mayor(Mejor, _Otro) -> Mejor.
