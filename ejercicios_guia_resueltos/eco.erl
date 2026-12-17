-module(eco).
-export([loop/0]).

loop() ->
    receive
        Msg -> 
            io:format("Echo: ~p\n", [Msg]),
            loop()
    end.