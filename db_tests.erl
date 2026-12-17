-module(db_tests).
-export([run/0]).

% Ejecuta todas las pruebas unitarias del modulo
run() ->
    test_basico(),
    io:format("test_basico OK~n"),
    test_consistencias(),
    io:format("test_consistencias OK~n"),
    test_concurrencia(),
    io:format("test_concurrencia OK~n"),
    io:format("Todas las pruebas pasaron.~n"),
    ok.

% Prueba inicio, detencion idempotente y operaciones put/get/rem con timestamps y tombstones
test_basico() ->
    ok = base_de_datos:stop(),
    ok = replica:stop(inexistente),
    ok = base_de_datos:start(db, 3),

    notfound = replica:get(k1, all, 'db-1'),
    ok = replica:put(k1, v1, 10, all, 'db-1'),
    {ok, v1, 10} = replica:get(k1, all, 'db-2'),

    ko = replica:put(k1, viejo, 5, all, 'db-2'),
    ko = replica:put(k1, igual, 10, all, 'db-3'),
    ok = replica:put(k1, v2, 20, all, 'db-3'),
    {ok, v2, 20} = replica:get(k1, all, 'db-1'),

    ko = replica:'rem'(k1, 15, all, 'db-1'),
    ok = replica:'rem'(k1, 25, all, 'db-1'),
    {ko, 25} = replica:get(k1, all, 'db-2'),
    ko = replica:put(k1, tarde, 22, all, 'db-3'),
    ok = replica:put(k1, v3, 30, all, 'db-2'),
    {ok, v3, 30} = replica:get(k1, all, 'db-1'),

    notfound = replica:'rem'(k2, 50, all, 'db-1'),
    {ko, 50} = replica:get(k2, all, 'db-2'),
    ko = replica:put(k2, tarde, 40, all, 'db-3'),
    ok = base_de_datos:stop().

% Prueba consistencias one y quorum ante replicas caidas y desactualizadas
test_consistencias() ->
    ok = base_de_datos:start(db, 5),
    ok = replica:stop('db-2'),
    ok = replica:stop('db-3'),
    ok = replica:put(clave_q, valor_q, 10, quorum, 'db-1'),
    {ok, valor_q, 10} = replica:get(clave_q, quorum, 'db-4'),

    % Al volver vacias db-2 y db-3, quorum elige el resultado de mayor timestamp
    replica:start('db-2', ['db-1', 'db-3', 'db-4', 'db-5']),
    replica:start('db-3', ['db-1', 'db-2', 'db-4', 'db-5']),
    {ok, valor_q, 10} = replica:get(clave_q, quorum, 'db-2'),

    % Con solo db-1 activa, consistencia one sigue respondiendo
    ok = replica:stop('db-2'),
    ok = replica:stop('db-3'),
    ok = replica:stop('db-4'),
    ok = replica:stop('db-5'),
    ok = replica:put(solo_uno, hola, 1, one, 'db-1'),
    {ok, hola, 1} = replica:get(solo_uno, one, 'db-1'),
    ok = base_de_datos:stop().

% Prueba que una operacion all pendiente no bloquea la replica ni genera deadlocks
test_concurrencia() ->
    Padre = self(),
    ParLento = spawn(fun() ->
        receive
            {replicar, _Op, Recolector} ->
                Padre ! llego_replicacion,
                receive seguir -> Recolector ! {ack, ok, 10} end
        end
    end),
    register(par_lento, ParLento),
    replica:start(r_coord, [par_lento]),

    spawn(fun() ->
        Res = replica:put(clave_lenta, 1, 10, all, r_coord),
        Padre ! {termino_all, Res}
    end),
    receive llego_replicacion -> ok end,

    {ok, 1, 10} = replica:get(clave_lenta, one, r_coord),
    ok = replica:put(otra, 2, 10, one, r_coord),

    ParLento ! seguir,
    receive {termino_all, ok} -> ok end,
    ok = replica:stop(r_coord),

    % Varios clientes operando al mismo tiempo sobre las 5 replicas
    ok = base_de_datos:start(db, 5),
    Replicas = ['db-1', 'db-2', 'db-3', 'db-4', 'db-5'],
    [spawn(fun() ->
        Coord = lists:nth((I rem 5) + 1, Replicas),
        Cons = lists:nth((I rem 3) + 1, [one, quorum, all]),
        replica:put(I, I * 10, I, Cons, Coord),
        replica:get(I, Cons, Coord),
        Padre ! {listo, I}
    end) || I <- lists:seq(1, 15)],
    lists:foreach(fun(I) -> receive {listo, I} -> ok end end, lists:seq(1, 15)),
    ok = base_de_datos:stop().
