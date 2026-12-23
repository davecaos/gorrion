-module(gorrion_ffi).

-export([with_connection/3]).

%% pog.transaction/2 always checks out with pgo's 5000 ms deadline
%% (https://github.com/lpil/pog/issues/82). It runs on a SingleConnection as
%% is, so the connection is checked out here, with the caller's deadline.
with_connection({pool, Name}, Timeout, Run) ->
    case pgo:checkout(Name, [{timeout, Timeout}]) of
        {ok, Ref, Conn} ->
            try
                {ok, Run({single_connection, Conn})}
            after
                pgo:checkin(Ref, Conn)
            end;
        {error, Reason} ->
            {error, Reason}
    end.
