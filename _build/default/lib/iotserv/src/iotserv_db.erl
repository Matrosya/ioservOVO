%%% Storage layer: ETS (RAM) + DETS (disk)
-module(iotserv_db).

-export([
    open/1,
    close/0,
    load_ets_from_dets/0,
    insert/2,
    lookup/1,
    update/2,
    delete/1
]).

-define(ETS, iotserv_ets).
-define(DETS, iotserv_dets).

-type id() :: integer().
-type device() :: map().
-type patch() :: map().

-spec open(file:filename_all()) -> ok | {error, term()}.
open(DetsFile) ->
    ensure_ets(),
    catch dets:close(?DETS),
    case dets:open_file(?DETS, [{file, DetsFile}, {type, set}]) of
        {ok, _Tab} -> ok;
        {error, Reason} -> {error, Reason}
    end.


-spec close() -> ok.
close() ->
    catch dets:sync(?DETS),
    catch dets:close(?DETS),
    case ets:info(?ETS) of
        undefined -> ok;
        _ -> ets:delete(?ETS)
    end,
    ok.

-spec load_ets_from_dets() -> {ok, non_neg_integer()} | {error, term()}.
load_ets_from_dets() ->
    try
        ets:delete_all_objects(?ETS),
        MaxId = dets:foldl(
            fun({Id, Device}, Acc) when is_integer(Id), is_map(Device) ->
                    ets:insert(?ETS, {Id, Device}),
                    max(Id, Acc);
               (_, Acc) ->
                    Acc
            end,
            0,
            ?DETS
        ),
        {ok, MaxId}
    catch
        Class:Reason:Stack ->
            {error, {Class, Reason, Stack}}
    end.

-spec insert(id(), device()) -> ok | {error, term()}.
insert(Id, Device) when is_integer(Id), is_map(Device) ->
    ets:insert(?ETS, {Id, Device}),
    ok = dets:insert(?DETS, {Id, Device}),
    ok = dets:sync(?DETS),
    ok;
insert(_, _) ->
    {error, badarg}.

-spec lookup(id()) -> {ok, device()} | not_found.
lookup(Id) when is_integer(Id) ->
    case ets:lookup(?ETS, Id) of
        [{Id, Device}] -> {ok, Device};
        [] -> not_found
    end;
lookup(_) ->
    not_found.

-spec update(id(), patch()) -> {ok, device()} | {error, not_found | badarg}.
update(Id, Patch) when is_integer(Id), is_map(Patch) ->
    case lookup(Id) of
        {ok, Device0} ->
            case apply_patch(Device0, Patch) of
                {ok, Device1} ->
                    ok = insert(Id, Device1),
                    {ok, Device1};
                {error, badarg} ->
                    {error, badarg}
            end;
        not_found ->
            {error, not_found}
    end;
update(_, _) ->
    {error, badarg}.

-spec delete(id()) -> ok | {error, not_found | badarg}.
delete(Id) when is_integer(Id) ->
    case ets:lookup(?ETS, Id) of
        [] -> {error, not_found};
        [_] ->
            ets:delete(?ETS, Id),
            ok = dets:delete(?DETS, Id),
            ok = dets:sync(?DETS),
            ok
    end;
delete(_) ->
    {error, badarg}.


%% Internal helpers
ensure_ets() ->
    case ets:info(?ETS) of
        undefined ->
            ets:new(?ETS, [named_table, set, public, {read_concurrency, true}, {write_concurrency, true}]),
            ok;
        _ ->
            ok
    end.

apply_patch(Device0, Patch) ->
    Allowed = #{name => true, address => true, temperature => true, metrics => true},
    try
        %% Validate keys
        _ = maps:fold(
            fun(K, _V, ok) ->
                    case maps:is_key(K, Allowed) of
                        true -> ok;
                        false -> erlang:error(badarg)
                    end
            end,
            ok,
            Patch
        ),
        Device1 = maps:merge(Device0, Patch),
        {ok, Device1}
    catch
        error:badarg -> {error, badarg}
    end.
