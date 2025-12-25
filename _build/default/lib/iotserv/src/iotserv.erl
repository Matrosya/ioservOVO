%%% gen_server: IoT devices management server
-module(iotserv).
-behaviour(gen_server).

%% Client API
-export([
    start_link/0,
    stop/0,
    add/4,
    delete/1,
    change/2,
    lookup/1
]).

%% gen_server callbacks
-export([init/1, handle_call/3, handle_cast/2, handle_info/2, terminate/2, code_change/3]).

-define(APP, iotserv).

-type id() :: integer().
-type device_name() :: binary() | list().
-type address() :: binary() | list().
-type temperature() :: number().
-type metric() :: {atom(), term()}.
-type metrics() :: [metric()].
-type device() :: #{
    id := id(),
    name := device_name(),
    address := address(),
    temperature := temperature(),
    metrics := metrics()
}.
-type patch() :: #{
    name => device_name(),
    address => address(),
    temperature => temperature(),
    metrics => metrics()
}.


%% State: next free id
-record(state, {next_id :: non_neg_integer(), dets_file :: file:filename_all()}).

%% Public API
-spec start_link() -> {ok, pid()} | {error, term()}.
start_link() ->
    gen_server:start_link({local, ?MODULE}, ?MODULE, [], []).

-spec stop() -> ok.
stop() ->
    gen_server:cast(?MODULE, stop).

-spec add(device_name(), address(), temperature(), metrics()) -> {ok, id()} | {error, term()}.
add(Name, Address, Temp, Metrics) ->
    gen_server:call(?MODULE, {add, Name, Address, Temp, Metrics}).

-spec delete(id()) -> ok | {error, not_found | badarg}.
delete(Id) ->
    gen_server:call(?MODULE, {delete, Id}).

-spec change(id(), patch()) -> {ok, device()} | {error, not_found | badarg}.
change(Id, Patch) ->
    gen_server:call(?MODULE, {change, Id, Patch}).

-spec lookup(id()) -> {ok, device()} | {error, not_found | badarg}.
lookup(Id) ->
    gen_server:call(?MODULE, {lookup, Id}).

%% gen_server callbacks
init([]) ->
    %% 1) Read JSON config from priv/iotserv.json (use jsx)
    {ok, DetsFile} = read_dets_file_from_json(),

    %% 2) Open DETS + create ETS, then load ETS from DETS
    case iotserv_db:open(DetsFile) of
        ok ->
            {ok, MaxId} = iotserv_db:load_ets_from_dets(),
            {ok, #state{next_id = MaxId + 1, dets_file = DetsFile}};
        {error, Reason} ->
            {stop, {cant_open_dets, Reason}}
    end.

handle_call({add, Name, Address, Temp, Metrics}, _From, St = #state{next_id = Id}) ->
    case validate_new_device(Name, Address, Temp, Metrics) of
        ok ->
            Device = #{id => Id, name => Name, address => Address, temperature => Temp, metrics => Metrics},
            ok = iotserv_db:insert(Id, Device),
            {reply, {ok, Id}, St#state{next_id = Id + 1}};
        {error, Err} ->
            {reply, {error, Err}, St}
    end;

handle_call({lookup, Id}, _From, St) ->
    Reply = case to_int_id(Id) of
        {ok, Id1} ->
            case iotserv_db:lookup(Id1) of
                {ok, Dev} -> {ok, Dev};
                not_found -> {error, not_found}
            end;
        error ->
            {error, badarg}
    end,
    {reply, Reply, St};

handle_call({delete, Id}, _From, St) ->
    Reply = case to_int_id(Id) of
        {ok, Id1} ->
            case iotserv_db:delete(Id1) of
                ok -> ok;
                {error, not_found} -> {error, not_found};
                {error, badarg} -> {error, badarg}
            end;
        error ->
            {error, badarg}
    end,
    {reply, Reply, St};

handle_call({change, Id, Patch0}, _From, St) ->
    Reply = case to_int_id(Id) of
        {ok, Id1} ->
            case normalize_patch(Patch0) of
                {ok, Patch} ->
                    iotserv_db:update(Id1, Patch);
                {error, badarg} ->
                    {error, badarg}
            end;
        error ->
            {error, badarg}
    end,
    {reply, Reply, St};

handle_call(_Msg, _From, St) ->
    {reply, {error, unknown_request}, St}.

handle_cast(stop, St) ->
    {stop, normal, St};
handle_cast(_Msg, St) ->
    {noreply, St}.

handle_info(_Info, St) ->
    {noreply, St}.

terminate(_Reason, _St) ->
    iotserv_db:close(),
    ok.

code_change(_OldVsn, St, _Extra) ->
    {ok, St}.

%% Helpers
read_dets_file_from_json() ->
    {ok, PrivDir} = priv_dir(),
    JsonPath = filename:join(PrivDir, "iotserv.json"),
    case file:read_file(JsonPath) of
        {ok, Bin} ->
            %% jsx expects JSON; return_maps makes it a map with binary keys
            Map = jsx:decode(Bin, [return_maps]),
            case maps:get(<<"dets_file">>, Map, undefined) of
                undefined -> {error, {config, missing_dets_file}};
                Val when is_binary(Val) -> {ok, binary_to_list(Val)};
                Val when is_list(Val) -> {ok, Val};
                _ -> {error, {config, bad_dets_file}}
            end;
        {error, Reason} ->
            {error, {config_read, JsonPath, Reason}}
    end.

priv_dir() ->
    case code:priv_dir(?APP) of
        {error, _} -> {ok, "priv"};
        Dir -> {ok, Dir}
    end.

validate_new_device(Name, Address, Temp, Metrics) ->
    case {is_name(Name), is_address(Address), is_number(Temp), is_list(Metrics)} of
        {true, true, true, true} -> ok;
        _ -> {error, badarg}
    end.

is_name(V) when is_binary(V); is_list(V) -> true;
is_name(_) -> false.

is_address(V) when is_binary(V); is_list(V) -> true;
is_address(_) -> false.

to_int_id(Id) when is_integer(Id), Id >= 0 -> {ok, Id};
to_int_id(_) -> error.

normalize_patch(Patch) when is_map(Patch) ->
    %% Just validate allowed keys; actual merge is in iotserv_db
    Allowed = [name, address, temperature, metrics],
    Keys = maps:keys(Patch),
    case lists:all(fun(K) -> lists:member(K, Allowed) end, Keys) of
        true -> {ok, Patch};
        false -> {error, badarg}
    end;
normalize_patch(_) ->
    {error, badarg}.
