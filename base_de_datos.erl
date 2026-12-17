-module(base_de_datos).
-export([start/2, stop/0]).

% Inicia N replicas registradas como <nombre>-1 .. <nombre>-N y guarda la lista para stop/0
start(Nombre, N) ->
    Nombres = [nombre_replica(Nombre, I) || I <- lists:seq(1, N)],
    lists:foreach(fun(R) ->
        Pares = [P || P <- Nombres, P =/= R],
        replica:start(R, Pares)
    end, Nombres),
    Pid = spawn(fun() -> admin(Nombres) end),
    register(base_de_datos, Pid),
    ok.

% Detiene todas las replicas si la base de datos esta en ejecucion
stop() ->
    case whereis(base_de_datos) of
        undefined ->
            ok;
        Pid ->
            Pid ! {stop, self()},
            receive ok -> ok end
    end.

% Proceso auxiliar que recuerda los nombres de las replicas para poder detenerlas
admin(Nombres) ->
    receive
        {stop, Cliente} ->
            lists:foreach(fun(R) -> replica:stop(R) end, Nombres),
            Cliente ! ok
    end.

% Construye el atomo <nombre>-<i> para registrar cada replica
nombre_replica(Nombre, I) ->
    list_to_atom(atom_to_list(Nombre) ++ "-" ++ integer_to_list(I)).
