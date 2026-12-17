# Base de datos NoSQL replicada en memoria (Erlang)

Base de datos clave-valor en memoria con `N` réplicas, resolución por `timestamp`, borrado lógico y tres niveles de consistencia (`one`, `quorum`, `all`).

## Cómo funciona

![Diagrama de procesos — put con consistencia quorum](diagrama.jpeg)

1. `base_de_datos:start(Nombre, N)` crea `N` réplicas registradas como `<nombre>-1` … `<nombre>-N`.
2. La réplica que recibe el pedido actúa como **coordinadora**: aplica la operación en su `map` local, reenvía `{replicar, Op, Recolector}` a las demás y sigue atendiendo pedidos sin bloquearse (sin *deadlocks*).
3. Si la consistencia es **`one`**, responde enseguida. Si es **`quorum`** (`N div 2 + 1`) o **`all`** (`N`), un proceso efímero **Recolector** junta los `ack` faltantes, elige la respuesta de **mayor `timestamp`** y responde al cliente con `{Ref, Respuesta}`.
4. Un `put` o `'rem'` solo pisa un dato si su `timestamp` es estrictamente mayor. Al borrar (`'rem'`), queda la marca `{eliminado, Ts}` para ignorar escrituras más viejas.

## Cómo usarla como cliente

### 1. Usando las funciones de `base_de_datos` y `replica`

```erlang
% 1. Iniciar 5 réplicas ('db-1' .. 'db-5')
base_de_datos:start(db, 5).

% 2. Escribir, leer y borrar eligiendo consistencia (one | quorum | all) y coordinadora
replica:put(clave, "hola", 1, quorum, 'db-1').   % -> ok | ko
replica:get(clave, all, 'db-3').                 % -> {ok, "hola", 1} | {ko, Ts} | notfound
replica:'rem'(clave, 2, quorum, 'db-2').         % -> ok | ko | notfound

% 3. Detener todas las réplicas
base_de_datos:stop().
```

> Nota: `rem` es palabra reservada en Erlang, por eso se llama como `replica:'rem'/4`.

### 2. Enviando mensajes directo a una réplica

Si un proceso cliente quiere hablar directo con una réplica por mensajes (sin usar `replica:put/get/'rem'`), debe enviar una tupla con un `Ref = make_ref()` y esperar `{Ref, Respuesta}`:

```erlang
Ref = make_ref(),
'db-1' ! {cliente, Op, Consistencia, self(), Ref},
receive
    {Ref, Respuesta} -> Respuesta
end.
```

- `Op` posibles:
  - `{put, Clave, Valor, Ts}` -> responde `ok` o `ko`
  - `{eliminar, Clave, Ts}` -> responde `ok`, `ko` o `notfound`
  - `{get, Clave}` -> responde `{ok, Valor, Ts}`, `{ko, Ts}` o `notfound`
- `Consistencia` posibles: `one`, `quorum` o `all`.

## Compilar y correr pruebas

```sh
erlc base_de_datos.erl replica.erl db_tests.erl
erl -noshell -s db_tests run -s init stop
```

Archivos del proyecto: `base_de_datos.erl`, `replica.erl`, `db_tests.erl` y `diagrama.jpeg`.
