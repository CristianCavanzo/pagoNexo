# Contexto de negocio: PagoNexo (plataforma de pagos y conciliación)

Este documento es el que le falta a la ruta original: explica **por qué** existen esas tablas antes de diseñar sus columnas. Los tipos de dato, constraints e índices siguen siendo tu ejercicio de la Fase 1 y Fase 2 — aquí solo te doy el negocio y lo mínimo que cada tabla necesita saber.

## El problema de negocio

Estás construyendo el motor de datos de **PagoNexo**, una plataforma tipo Stripe/Adyen a pequeña escala. PagoNexo no le vende al consumidor final: le vende infraestructura de pagos a otras empresas.

Actores:

- **Tenant**: una empresa cliente de PagoNexo (un marketplace, una fintech, un e-commerce). Cada tenant tiene su propio contrato y configuración, y sus datos nunca deben mezclarse con los de otro tenant.
- **Merchant**: dentro de un tenant puede haber muchos merchants (ej. un marketplace con miles de vendedores). Cada merchant tiene su propio balance, moneda operativa y estado de aprobación (KYC).
- **Cliente final**: quien paga. No se modela como tabla propia porque el foco del proyecto es el motor de pagos, no el CRM.

## El flujo que las tablas deben soportar

1. Un merchant solicita cobrar a un cliente → esto crea un **payment_request** (la intención de cobro, con monto, moneda y una `idempotency_key` para que reintentar la petición HTTP no duplique el cobro).
2. PagoNexo intenta ejecutar ese cobro contra uno o más procesadores externos. Cada intento se registra como un **payment_attempt** (puede fallar y reintentarse con otro gateway).
3. Cuando un intento tiene éxito, o se agotan los reintentos, se consolida en un **payment**: el resultado final de ese payment_request.
4. Cada movimiento real de dinero (el cobro, la comisión de PagoNexo, la liquidación al merchant) debe quedar en un **ledger de doble entrada**. No basta con guardar "el balance actual": eso no es auditable ni reconstruible ante una disputa. Por eso existen **ledger_accounts** (las cuentas contables: balance del merchant, comisiones de la plataforma, cuenta puente con el procesador, reservas) y **ledger_entries** (cada línea de débito/crédito; la suma de las entradas de una misma transacción siempre debe dar cero).
5. Los procesadores notifican eventos async vía **webhooks**, que pueden llegar duplicados o desordenados. **webhook_events** debe permitir detectar duplicados por un id externo y procesarlos de forma idempotente.
6. Cuando algo pasa dentro de PagoNexo (un pago se completa, cambia un ledger) hay que avisarle a sistemas externos sin caer en el problema del "dual write" (escribir en la base y publicar un evento no son atómicos por naturaleza). Para eso existe el patrón **outbox**: **outbox_events** guarda, en la misma transacción del cambio de negocio, el evento que hay que publicar después.
7. Periódicamente hay que conciliar los registros propios contra el estado de cuenta del procesador externo. **reconciliation_batches** es una corrida de conciliación (ej. "julio 2026 contra procesador X") y **reconciliation_items** es cada línea comparada, con su resultado.
8. Todo cambio sensible (quién aprobó un reembolso, quién cambió el estado de un merchant) queda en **audit_logs**: en un sistema financiero la trazabilidad no es opcional.
9. Todo esto bajo **multi-tenancy real**: dos tenants nunca deben poder ver ni tocar los datos del otro, ni por accidente ni por un bug de aplicación.
10. Y bajo **alto volumen y concurrencia**: miles de payment_requests por minuto, varios workers procesando webhooks y outbox_events en paralelo, sin duplicar cobros ni perder eventos.

## Qué debe resolver cada tabla

### `tenants`
Representa a cada cliente de PagoNexo (aislamiento de datos, configuración, facturación).
Necesita saber al menos: identificador único, nombre legal/comercial, estado (activo, suspendido, en revisión), moneda/país por defecto, fecha de alta, configuración flexible (buen candidato a JSONB: límites, features habilitadas).

### `merchants`
Cada vendedor/comercio dentro de un tenant, con su propio balance y estado de aprobación.
Necesita: identificador único, tenant al que pertenece, razón social/nombre comercial, estado (pendiente, aprobado, suspendido, rechazado), rubro/categoría, moneda operativa, fecha de alta y de aprobación.

### `payment_requests`
La intención de cobro antes de que exista un pago real; aquí vive la idempotencia de cara al cliente API.
Necesita: identificador único, tenant y merchant, referencia externa del merchant, monto y moneda solicitados, idempotency key, estado (creada, en proceso, completada, fallida, expirada), metadata flexible (JSONB), fecha de creación y expiración.

### `payments`
El resultado consolidado de un payment_request: lo que realmente se cobró (o no).
Necesita: identificador único, payment_request al que pertenece, estado final (aprobado, rechazado, revertido), monto y moneda efectivamente cobrados, método de pago usado, fecha de creación y finalización.

### `payment_attempts`
Cada intento individual de cobro — pueden ser varios por un mismo payment si hay reintentos o fallback entre gateways.
Necesita: identificador único, payment al que pertenece, número de intento, gateway usado, id de transacción del gateway externo, código y mensaje de respuesta, estado del intento, fecha.

### `idempotency_keys`
Ya viene bien diseñada en la ruta original — es el mecanismo de deduplicación de solicitudes API.

### `ledger_accounts`
El plan de cuentas contables: no hay un balance suelto, hay cuentas tipadas.
Necesita: identificador único, tenant (y merchant si es cuenta de merchant, nullable si es cuenta de plataforma), tipo de cuenta (balance de merchant, ingresos de plataforma, cuenta puente con procesador, reserva), moneda, fecha de creación.

### `ledger_entries`
Cada movimiento contable individual. Nunca se actualiza un balance directamente: se inserta un nuevo movimiento.
Necesita: identificador único, cuenta contable, pago relacionado (si aplica), tipo de movimiento (débito/crédito), monto y moneda, referencia de transacción (para agrupar todos los movimientos de una misma operación y verificar que sumen cero), descripción, fecha.

### `webhook_events`
Recibir notificaciones externas de forma confiable, detectando duplicados.
Necesita: identificador único, tenant, origen (qué procesador envió el evento), tipo de evento, id externo del evento (clave para deduplicar), payload (JSONB), fecha de recepción y procesamiento, estado.

### `outbox_events`
Publicar eventos de dominio de forma atómica junto con el cambio de negocio.
Necesita: identificador único, tipo de entidad de origen y su id, tipo de evento, payload (JSONB), fecha de creación, fecha de procesamiento (null mientras esté pendiente), estado.

### `reconciliation_batches`
Agrupa una corrida de conciliación contra un procesador en un periodo dado.
Necesita: identificador único, tenant, procesador contra el que se concilia, periodo (inicio/fin), estado (en progreso, completado, con discrepancias), totales conciliados/no conciliados, fechas de ejecución.

### `reconciliation_items`
El detalle línea por línea de una conciliación.
Necesita: identificador único, batch al que pertenece, pago relacionado (si se encontró), id de transacción externo, monto esperado vs. real, resultado (coincide, no coincide, falta), notas.

### `audit_logs`
Trazabilidad de cambios sensibles para cumplimiento y soporte.
Necesita: identificador único, tenant, actor (usuario o servicio), acción realizada, tipo e id de la entidad afectada, valor anterior y nuevo (JSONB), fecha, IP/origen (opcional).

## Nota importante

Esto es el "qué necesita saber cada tabla", no el DDL final. Diseñar los tipos exactos (`numeric` vs `int`, `timestamptz` vs `date`), decidir qué constraints van en la base de datos vs. en la aplicación, y justificar cada índice — eso sigue siendo tuyo, y es exactamente lo que la Fase 1 y Fase 2 de la ruta original te piden que aprendas a hacer.
