# Prueba técnica — Sistema de gestión operativa S&C

Tres archivos: [schema.sql](schema.sql), [pedido_workflow.rb](pedido_workflow.rb), este README.

## Decisiones de diseño

**Estados en columna, no en tabla propia.** Los cinco estados son parte del flujo de negocio y el código los conoce de forma explícita. Una tabla `order_states` solo agrega joins: cualquier estado nuevo implica deploy de código de todas maneras, no basta con `INSERT`. Se modela como `VARCHAR(32)` con validación en la aplicación (`STATES` en el servicio). Un `ENUM` de MySQL sería equivalente pero más rígido para migrar.

**Auditoría en tabla separada con `from_state` y `to_state`.** No uso PaperTrail ni versionado genérico: el flujo es dominio de negocio, no atributos arbitrarios. `order_state_transitions` guarda `order_id`, `from_state`, `to_state`, `performed_by_user_id`, `performed_by_area`, `reason` y `occurred_at`. Con eso se reconstruye la línea de tiempo de un pedido en una sola query y alimenta directo los KPIs operativos.

**Índices.** Los críticos: `orders.state` y `orders(state, updated_at)` para bandejas de trabajo por área ordenadas por actividad; `order_state_transitions(order_id, occurred_at)` para reconstruir historial de un pedido; `order_state_transitions(to_state, occurred_at)` para reportes tipo "cuántos pedidos pasaron a colocado esta semana". No indexé columnas sin patrón de lectura definido.

**Servicio como clase independiente.** `PedidoWorkflow::Transition#call` recibe pedido, estado destino, usuario y log. El modelo no lleva callbacks ni lógica de flujo: en Rails real esta clase envolvería transiciones AASM y sería la única vía para cambiar `state` (nunca asignación directa). Los efectos colaterales (correos, jobs) se disparan después de persistir, fuera de la transacción.

**Errores diferenciados vía objeto `Result`, no excepciones.** Cuatro `error_code` tipados: `:unknown_state`, `:invalid_transition`, `:unauthorized_role`, `:business_rule_violation`. Distinguirlos permite respuestas HTTP distintas (422 vs 403) y mensajes claros al operador. Las excepciones quedan para fallos genuinamente excepcionales, no para reglas de negocio esperadas.

**Cuatro validaciones implementadas:** (1) estado destino conocido, (2) transición permitida por el flujo, (3) rol con permiso para esa transición específica, (4) regla de negocio condicional: no se puede marcar `colocado` sin candidata asignada. Las dos primeras son estructurales, las dos últimas dependen de contexto — separación deliberada.

## Para producción real

- Envolver `apply_transition` en `ActiveRecord::Base.transaction` para atomicidad entre cambio de estado y auditoría.
- Correos al cliente, sincronizaciones y recálculo de KPIs se disparan en jobs Sidekiq *después* de persistir, nunca dentro de la transacción.
- Autorización HTTP con Pundit a nivel controller, complementaria al rol validado aquí (defensa en profundidad).
- Tests por transición válida, por cada modo de falla, y de concurrencia sobre `seleccionada → colocado`.
- `add_index :orders, :state` con `algorithm: :inplace` si la tabla ya es grande en producción.
