-module(cuenta).
-export([start/1, depositar/2, retirar/2, congelar/2]).

start(Saldo) ->
    spawn(fun() -> loop(Saldo) end).

depositar(Cuenta, Monto) ->
    Cuenta ! {depositar, Monto}.

retirar(Cuenta,  Monto) ->
    Cuenta ! {retirar, Monto}.

congelar(Cuenta, Estado) ->
    Cuenta ! {congelar, Estado}.

loop(Saldo) ->
    receive
        {depositar,  Monto} ->
            io:format("Deposito realizado con exito, saldo actual:  ~p~n", [Saldo + Monto]),
            loop(Saldo + Monto);

        {retirar,  Monto} ->
            if not(Saldo - Monto >= 0) ->
                io:format("Fondos insuficientes, esperando"),
                loop(Saldo);
            true ->
                io:format("Retiro realizado con exito, saldo actual:  ~p~n", [Saldo - Monto]),
                loop(Saldo - Monto)
            end;

        {congelar, true}->
            io:format("Congelando cuenta"),
            congelada(Saldo)
    end.

congelada(Saldo) ->
    receive
        {congelar, false}->
            loop(Saldo);
        
        {depositar,  _} ->
            io:format("Cuenta congelada no puede depositar"),
            congelada(Saldo);

        {retirar,  _} ->
            io:format("Cuenta congelada no puede retirar"),
            congelada(Saldo)
    end.