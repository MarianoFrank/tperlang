-module(call).
-export([loop/0]).

loop() ->
    receive
        {Msg, Other} ->
            io:format("Received ~p\n", [Msg]),
            Other ! Msg,
            loop()
    end.