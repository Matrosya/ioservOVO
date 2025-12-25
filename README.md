# iotserv — OTP-сервер управления IoT-устройствами (gen_server + ETS + DETS + JSON + rebar3)

Проект реализует OTP-приложение для управления IoT-устройствами на Erlang/OTP.

## Что реализованно

- **gen_server**: сервер `iotserv` реализует поведение `gen_server`.
- **API пользователя**:
  - `add/4` — добавить устройство, возвращает уникальный `Id`
  - `delete/1` — удалить устройство по `Id`
  - `change/2` — изменить параметры устройства по `Id`
  - `lookup/1` — найти устройство по `Id`
- **Хранилище**:
  - данные хранятся в **ETS** и синхронно пишутся в **DETS**
  - при запуске ETS заполняется данными из DETS
- **Конфиг JSON**:
  - путь к файлу DETS читается из JSON-конфига (используется библиотека `jsx`)
- **Отдельный модуль БД**:
  - функции работы с ETS/DETS вынесены в `iotserv_db.erl`
- **Супервизор**:
  - `iotserv_sup` перезапускает `iotserv` при аварийном завершении
- **rebar3 (шаблон app)**:
  - сборка и запуск через `rebar3`

## Запуск



```powershell
.\rebar3 clean
.\rebar3 compile
.\rebar3 shell
```


```erlang
application:ensure_all_started(iotserv).
```

## Сценарий тестирования

### Сборка/запуск

```text
PS C:\Users\Vladimir\Desktop\Статы\Erlang\ioservOVO> .\rebar3 clean
===> Cleaning out iotserv...

PS C:\Users\Vladimir\Desktop\Статы\Erlang\ioservOVO> .\rebar3 compile
===> Verifying dependencies...
===> Analyzing applications...
===> Compiling iotserv

PS C:\Users\Vladimir\Desktop\Статы\Erlang\ioservOVO> .\rebar3 shell
===> Verifying dependencies...
===> Analyzing applications...
===> Compiling iotserv
Erlang/OTP 28 [erts-16.1] [source] [64-bit] [smp:8:8] [ds:8:8:10] [async-threads:1] [jit:ns]

Eshell V16.1 (press Ctrl+G to abort, type help(). for help)
```

### API: add / lookup / change / delete

```text
1> application:ensure_all_started(iotserv).
{ok,[jsx,iotserv]}

2> whereis(iotserv).
<0.183.0>

3> {ok, Id1} = iotserv:add("Boiler-1", "Lab 401", 42, [{water_consumption,124}]).
{ok,1}

4> iotserv:lookup(Id1).
{ok,#{id => 1,name => "Boiler-1",address => "Lab 401",
      metrics => [{water_consumption,124}],
      temperature => 42}}

5> iotserv:change(Id1, #{temperature => 45, metrics => [{water_consumption,130},{temp,45}]}).
{ok,#{id => 1,name => "Boiler-1",address => "Lab 401",
      metrics => [{water_consumption,130},{temp,45}],
      temperature => 45}}

6> iotserv:delete(Id1).
ok

7> iotserv:lookup(Id1).
{error,not_found}
```

### Проверка супервизора (перезапуск после аварии)

```text
8>
   %% тест супервизора:
   Pid1 = whereis(iotserv),
   exit(Pid1, kill),
   timer:sleep(200),
   Pid2 = whereis(iotserv),
   {Pid1, Pid2, Pid1 =/= Pid2}.
=SUPERVISOR REPORT==== 26-Dec-2025::02:16:38.103000 ===
    supervisor: {local,iotserv_sup}
    errorContext: child_terminated
    reason: killed
    offender: [{pid,<0.183.0>},
               {id,iotserv},
               {mfargs,{iotserv,start_link,[]}},
               {restart_type,permanent},
               {significant,false},
               {shutdown,2000},
               {child_type,worker}]

{<0.183.0>,<0.195.0>,true}
```

### Проверка синхронизации ETS/DETS и восстановления при рестарте

```text
9> {ok, Id2} = iotserv:add("Sensor-2", "Hall", 10, [{mem_load,5}]),
   ets:lookup(iotserv_ets, Id2),
   dets:lookup(iotserv_dets, Id2).
[{1,
  #{id => 1,name => "Sensor-2",address => "Hall",
    metrics => [{mem_load,5}],
    temperature => 10}}]

10> application:stop(iotserv).
=INFO REPORT==== 26-Dec-2025::02:18:39.491000 ===
    application: iotserv
    exited: stopped
    type: temporary

ok

11> application:ensure_all_started(iotserv).
{ok,[iotserv]}

12> iotserv:lookup(Id2).
{ok,#{id => 1,name => "Sensor-2",address => "Hall",
      metrics => [{mem_load,5}],
      temperature => 10}}
```

> После `application:stop(iotserv).` зависимость `jsx` остаётся запущенной, поэтому повторный `ensure_all_started(iotserv)` может вернуть только `[iotserv]` (поднялось только то, чего не было запущено).

