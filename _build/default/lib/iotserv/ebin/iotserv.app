{application,iotserv,
             [{description,"IoT devices server (gen_server + ETS + DETS)"},
              {vsn,"0.1.0"},
              {modules,[iotserv,iotserv_app,iotserv_db,iotserv_sup]},
              {registered,[iotserv,iotserv_sup]},
              {applications,[kernel,stdlib,jsx]},
              {mod,{iotserv_app,[]}},
              {env,[]}]}.
