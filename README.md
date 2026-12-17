# Base de datos NoSQL replicada en memoria (Erlang)

Almacenamiento clave-valor replicado en memoria inspirado en Dynamo y Cassandra. Cada dato guarda su valor y un `timestamp`, con soporte para borrado lógico (*tombstones*) y tres niveles de consistencia (`one`, `quorum`, `all`).

## Cómo funciona

![Diagrama de procesos — put con consistencia quorum](diagrama.jpeg)

1. **Inicio (`base_de_datos:start/2`)**: crea `N` procesos réplica registrados como `<nombre>-1` … `<nombre>-N`. Cada réplica conoce los nombres de las demás (*peers*) y mantiene su propio diccionario en memoria (`map`).
2. **Coordinación sin bloqueos (`replica.erl`)**: cuando un cliente envía una operación (`put`, `'rem'` o `get`) a una réplica coordinadora, esta:
   - Aplica la operación en su diccionario local.
   - Reenvía `{replicar, Op, Recolector}` al resto de las réplicas vivas.
   - Vuelve de inmediato a atender nuevos mensajes, evitando bloqueos y *deadlocks* incluso si hay operaciones `all` pendientes entre distintas réplicas.
3. **Proceso Recolector efímero**:
   - Si la consistencia es **`one`**, responde al cliente enseguida con el resultado local.
   - Si es **`quorum`** (`N div 2 + 1` respuestas) o **`all`** (`N` respuestas), crea un proceso **Recolector** por pedido que espera solo los `ack` faltantes, elige la respuesta con **mayor timestamp** y la devuelve al cliente usando un `Ref` único. Los `ack` tardíos que lleguen después se descartan automáticamente cuando el recolector termina.
4. **Resolución por timestamp**:
   - Un `put` o `'rem'` solo sobrescribe si el `timestamp` recibido es estrictamente mayor al almacenado.
   - Al eliminar una clave (`'rem'`), se conserva una marca `{eliminado, Ts}` para rechazar escrituras viejas con `timestamp` menor y devolver `{ko, Ts}` en lecturas posteriores.

## Archivos principales

- `base_de_datos.erl`: inicio (`start/2`) y detención (`stop/0`) del clúster de réplicas.
- `replica.erl`: lógica de cada réplica, replicación, recolector y operaciones `put/5`, `'rem'/4`, `get/3`.
- `db_tests.erl`: pruebas unitarias de ciclo de vida, timestamps, consistencias y concurrencia sin *deadlocks*.
- `diagrama.jpeg`: diagrama del flujo de mensajes para un `put` con consistencia `quorum`.

## Compilación y pruebas

```sh
erlc base_de_datos.erl replica.erl db_tests.erl
erl -noshell -s db_tests run -s init stop
```

Ejemplo rápido en consola (`erl`):

```erlang
base_de_datos:start(db, 5).
replica:put(clave, "hola", 1, quorum, 'db-1').
replica:get(clave, all, 'db-3').
replica:'rem'(clave, 2, quorum, 'db-2').
base_de_datos:stop().
```
