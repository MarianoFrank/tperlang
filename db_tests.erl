-module(db_tests).
-export([run/0]).

run() ->
    ejecutar("ciclo_de_vida", fun test_ciclo_de_vida/0),
    ejecutar("timestamps_y_tombstones", fun test_timestamps_y_tombstones/0),
    ejecutar("consistencias", fun test_consistencias/0),
    ejecutar("concurrencia_sin_deadlock", fun test_concurrencia_sin_deadlock/0),
    io:format("Todas las pruebas pasaron correctamente.~n"),
    ok.

ejecutar(Nombre, Fun) ->
    io:format("Ejecutando ~s... ", [Nombre]),
    Fun(),
    io:format("OK~n").

test_ciclo_de_vida() ->
    ok = base_de_datos:stop(),
    ok = replica:stop('inexistente'),
    ok = base_de_datos:start(db, 3),
    true = is_pid(whereis('db-1')),
    true = is_pid(whereis('db-2')),
    true = is_pid(whereis('db-3')),
    DupError = try
        replica:start('db-1', []),
        no_fallo
    catch
        error:already_started -> fallo_esperado
    end,
    fallo_esperado = DupError,
    ok = base_de_datos:stop(),
    undefined = whereis('db-1'),
    undefined = whereis('db-2'),
    undefined = whereis('db-3').

test_timestamps_y_tombstones() ->
    ok = base_de_datos:start(db, 3),
    try
        notfound = replica:get(k1, all, 'db-1'),
        ok = replica:put(k1, v1, 10, all, 'db-1'),
        {ok, v1, 10} = replica:get(k1, all, 'db-2'),

        ko = replica:put(k1, v_viejo, 5, all, 'db-2'),
        ko = replica:put(k1, v_igual, 10, all, 'db-3'),
        {ok, v1, 10} = replica:get(k1, all, 'db-1'),

        ok = replica:put(k1, v2, 20, all, 'db-3'),
        {ok, v2, 20} = replica:get(k1, all, 'db-1'),

        ko = replica:'rem'(k1, 15, all, 'db-1'),
        {ok, v2, 20} = replica:get(k1, all, 'db-2'),

        ok = replica:'rem'(k1, 25, all, 'db-1'),
        {ko, 25} = replica:get(k1, all, 'db-2'),
        ko = replica:put(k1, v_tarde, 22, all, 'db-3'),

        ok = replica:put(k1, v3, 30, all, 'db-2'),
        {ok, v3, 30} = replica:get(k1, all, 'db-1'),

        notfound = replica:'rem'(k_nueva, 50, all, 'db-1'),
        {ko, 50} = replica:get(k_nueva, all, 'db-2'),
        ko = replica:put(k_nueva, val, 40, all, 'db-3')
    after
        ok = base_de_datos:stop()
    end.

test_consistencias() ->
    ok = base_de_datos:start(db, 5),
    try
        % Con 2 de 5 replicas caidas, quorum (3) sigue funcionando.
        ok = replica:stop('db-2'),
        ok = replica:stop('db-3'),
        ok = replica:put(q_key, valor_q, 10, quorum, 'db-1'),
        {ok, valor_q, 10} = replica:get(q_key, quorum, 'db-4'),

        % Al reiniciar vacias db-2 y db-3, quorum desde db-2 toma el mayor timestamp.
        replica:start('db-2', ['db-1', 'db-3', 'db-4', 'db-5']),
        replica:start('db-3', ['db-1', 'db-2', 'db-4', 'db-5']),
        {ok, valor_q, 10} = replica:get(q_key, quorum, 'db-2'),

        % Con solo db-1 viva, consistencia one sigue respondiendo.
        ok = replica:stop('db-2'),
        ok = replica:stop('db-3'),
        ok = replica:stop('db-4'),
        ok = replica:stop('db-5'),
        ok = replica:put(solo_uno, hola, 1, one, 'db-1'),
        {ok, hola, 1} = replica:get(solo_uno, one, 'db-1')
    after
        ok = base_de_datos:stop()
    end.

test_concurrencia_sin_deadlock() ->
    % 1. Verifica que una operacion all pendiente no bloquea otros pedidos en la coordinadora.
    Padre = self(),
    PeerLento = spawn(fun() ->
        receive
            {replicar, _Op, ColPid} ->
                Padre ! replicacion_recibida,
                receive liberar -> ColPid ! {ack, {res, ok, 10}} end
        end
    end),
    register(peer_lento, PeerLento),
    replica:start(r_coord, [peer_lento]),
    try
        spawn(fun() ->
            Res = replica:put(clave_lenta, 1, 10, all, r_coord),
            Padre ! {fin_all, Res}
        end),
        receive replicacion_recibida -> ok end,

        % Mientras el put con all espera a peer_lento, r_coord atiende otros pedidos.
        {ok, 1, 10} = replica:get(clave_lenta, one, r_coord),
        ok = replica:put(otra, 2, 10, one, r_coord),

        PeerLento ! liberar,
        receive
            {fin_all, ok} -> ok
        after 2000 ->
            error(timeout_all)
        end
    after
        catch unregister(peer_lento),
        ok = replica:stop(r_coord)
    end,

    % 2. Multiples clientes concurrentes sobre las 5 replicas.
    ok = base_de_datos:start(db, 5),
    try
        Replicas = ['db-1', 'db-2', 'db-3', 'db-4', 'db-5'],
        Clientes = [spawn(fun() ->
            Coord = lists:nth((I rem 5) + 1, Replicas),
            Cons = lists:nth((I rem 3) + 1, [one, quorum, all]),
            _ = replica:put(I, I * 10, I, Cons, Coord),
            _ = replica:get(I, Cons, Coord),
            Padre ! {cliente_ok, I}
        end) || I <- lists:seq(1, 20)],
        lists:foreach(fun(I) ->
            receive
                {cliente_ok, I} -> ok
            after 3000 ->
                error({timeout_cliente, I})
            end
        end, lists:seq(1, length(Clientes)))
    after
        ok = base_de_datos:stop()
    end.
