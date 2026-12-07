# API

Todas las rutas piden `Authorization: Bearer <API_TOKEN>`. Errores: `{ "error": { "code", "message", "details" } }`.

| Método y ruta | Qué hace |
|---|---|
| `POST /imports/movements` | Cartola CSV (cuerpo `text/csv` o campo `file`). `201` con `nuevos`, `duplicados`, `cargos_ignorados`, `errores[{row,reason}]`, `statement_id` |
| `POST /imports/invoices` | Facturas CSV. `201` con `nuevos`, `duplicados`, `errores` |
| `POST /reconciliations` | Recalcula las propuestas pendientes. `201` con conteos |
| `GET /matches?status=` | `sugerida`, `revisar`, `confirmada`, `rechazada`; con razones y `confirmable` |
| `GET /matches/:id` | Una propuesta |
| `POST /matches/:id/confirm` | Solo 1↔1 por el monto completo. `422 manual_review_required`, `409 not_pending` / `saldo_insuficiente` / `movement_taken` |
| `POST /matches/:id/reject` | Descarta la propuesta (no se vuelve a proponer) |
| `GET /collections` | Cobranza por cliente: tramos, prioridad, referencia de pago, `excluidas` |
| `GET /reports/summary` | Totales, cargos y duplicados ignorados, saldo por cobrar |
| `GET /audit_events` | Últimos 200 eventos de la bitácora |

## CSV
- Cartola: `fecha;glosa;monto` (alias `descripcion`, `detalle`, `abono`; opcional `referencia`). Fechas `aaaa-mm-dd`, `dd/mm/aaaa`, `dd-mm-aaaa`.
- Facturas: `folio;rut;razon_social;monto;emision;vencimiento` (+ `tipo_dte` 33/34/61, `saldo`, `folio_referencia`).

## Estados de una propuesta
`sugerida` (el motor la ve segura, pero no aplicó nada) · `revisar` (ambigua, parcial, agrupada, con evidencia en contra) · `confirmada` · `rechazada`.
