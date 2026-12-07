# Decisiones

## Por qué un backend si ya había un conciliador en el navegador
La versión web guarda todo en el navegador. Un sistema real necesita cosas que ahí no existen: más de una cartola que se traslapa,
varias personas, un historial que no se pueda reescribir y un servidor que sea la fuente de la verdad de la deuda.

## El motor es Ruby puro
`app/services/conciliacion/*` no toca la base de datos ni el reloj: recibe abonos y facturas y devuelve propuestas.
Se prueba sin base, es determinista y es el mismo diseño de dos pasos del original: **candidatos** (caro) y **asignación** (barato).
`Reconciler` es el único que lo conecta con ActiveRecord.

## Qué se portó igual (y se prueba con paridad)
Reglas y pesos (monto 45/40, RUT +30, folio +20/+15, referencia +50, folio contradictorio −25, referencia ajena −30, referencia inválida,
nombre ≤15, fecha +5), umbrales (auto 80, mínimo 55), ventana de ambigüedad de 5 puntos, notas de crédito que descuentan el neto,
pagos agrupados solo para clientes nombrados por RUT o folio (con tope de 6 facturas y presupuesto de 50.000 nodos) y pagos parciales
solo si la glosa trae RUT **y** folio.

## Qué cambia respecto del original, a propósito
| Tema | Original (navegador) | Esta API | Por qué |
|---|---|---|---|
| "Auto" | Aplica el saldo al mostrar | Queda `sugerida`; **nada mueve saldos hasta confirmar** | Con plata real, una máquina no cierra sola un pago |
| Qué se confirma | Cualquier propuesta | Solo 1 abono ↔ 1 factura por el monto completo | Parciales y agrupados son ambiguos; los decide una persona |
| Cobranza | Descuenta lo "auto" | Excluye toda factura con un pago pendiente de confirmar | No reclamar a quien probablemente ya pagó |
| "Hoy" | Lo da el navegador | Lo calcula el servidor en `America/Santiago` | El cliente no puede alterar la antigüedad de la deuda |
| Duplicados | Avisa abonos idénticos | Clave natural única; ignora repetidos entre cartolas | Las cartolas reales se traslapan |
| Cargos | Se descartan | Se descartan **y se cuentan** en el informe | Que no desaparezcan en silencio |
| Alias de pagador | Existe | No portado en el MVP | Suma poco y nunca basta; fuera de alcance |
| Tolerancia | Configurable | Existe en el motor (por defecto 0), la API no la expone | Un peso de diferencia es una decisión humana |

## Dinero
Enteros (`bigint`) en pesos, sin decimales; el CSV nunca adivina un formato dudoso (`1.190,50` es error, no 1190).
`CHECK` en la base: `saldo` entre 0 y `monto`, `aplicado > 0`, abonos `> 0`; un abono solo puede tener **una** confirmación (índice único parcial).

## Confirmar
`DecideMatch.confirm` corre en una transacción con la propuesta y la factura bloqueadas (`lock`), revisa saldo y estado, baja el saldo,
escribe la bitácora y descarta las demás propuestas pendientes que usaban ese abono o esa factura. Confirmar dos veces da `409`.

## Rechazar
Una propuesta rechazada **no se vuelve a proponer** en la siguiente corrida (se compara abono + conjunto de facturas).

## Seguridad
Token de servicio por `Authorization: Bearer`, comparado en tiempo constante; sin `API_TOKEN` no entra nadie.
CSV de hasta 2 MB y 10.000 filas. La bitácora no se actualiza ni se borra desde el modelo. Brakeman y bundler-audit en CI.
Fuera de alcance del MVP: usuarios y roles, un token por persona, limitación de tasa, borrado de datos personales.

## Limitaciones honestas
- Una sola base y una sola moneda; las facturas importadas no se actualizan al reimportar.
- El puntaje es heurístico; por eso los parciales, agrupados y las dudas pasan por una persona.
- La paridad con el núcleo TS se probó con los CSV de ejemplo, no con todos los casos del original.
