-module(base_de_datos).
-export([start/2, stop/0]).

start(Nombre, N) when is_atom(Nombre), is_integer(N), N > 0 ->
    case whereis(?MODULE) of
        undefined ->
            Nombres = [nombre_replica(Nombre, I) || I <- lists:seq(1, N)],
            lists:foreach(fun(R) ->
                Peers = [P || P <- Nombres, P =/= R],
                replica:start(R, Peers)
            end, Nombres),
            Pid = spawn(fun() -> loop_admin(Nombres) end),
            register(?MODULE, Pid),
            ok;
        _ ->
            error(already_started)
    end.

stop() ->
    case whereis(?MODULE) of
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

loop_admin(Nombres) ->
    receive
        {stop, From, Ref} ->
            lists:foreach(fun(R) -> replica:stop(R) end, Nombres),
            catch unregister(?MODULE),
            From ! {Ref, ok}
    end.

nombre_replica(Nombre, I) ->
    list_to_atom(atom_to_list(Nombre) ++ "-" ++ integer_to_list(I)).
