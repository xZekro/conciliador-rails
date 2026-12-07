# Conciliador bancario — API en Rails

Backend que concilia **abonos de una cartola** con **facturas por cobrar** (Chile: RUT, folios DTE, CLP enteros).
Es la versión servidor del [conciliador-bancario](https://github.com/xZekro/conciliador-bancario) (TypeScript, en el navegador):
el mismo motor de puntaje portado a Ruby, más lo que un backend tiene que resolver y una app de navegador no:
**persistencia, duplicados entre cartolas, auditoría y qué se puede confirmar sin una persona.**

> Datos de ejemplo 100 % ficticios.

## Qué hace

1. **Importa** cartolas y facturas en CSV (`;` o `,`). Una fila mala se informa con su número y no tumba el archivo.
2. **Sin duplicados**: si dos cartolas se traslapan, un abono ya cargado se ignora (clave natural: fecha + monto + glosa normalizada + referencia + n.º de ocurrencia). Dos pagos reales idénticos del mismo archivo se conservan.
3. **Cargos fuera**: los montos negativos o cero no son abonos; se ignoran y se **cuentan** en el informe.
4. **Propone calces** con puntaje y razones en español (monto, RUT, folio, referencia de pago con dígito verificador, nombre, fecha; notas de crédito; pagos agrupados y parciales).
5. **Confirma solo 1 abono ↔ 1 factura por el monto completo.** Parciales, agrupados y con diferencia quedan como sugerencias para revisión manual (la API responde `422 manual_review_required`).
6. **Cobranza en el servidor**: antigüedad por tramos, prioridad ponderada y explicación; una factura con un pago pendiente de confirmar **no se cobra todavía**.
7. **Bitácora de solo agregar** de cada importación, corrida y decisión.

## Correr

```bash
cd api
bundle install
bin/rails db:create db:migrate
API_TOKEN=un-token-largo bin/rails server
```

```bash
# Importar, conciliar, revisar, confirmar
curl -H "Authorization: Bearer $API_TOKEN" -H "Content-Type: text/csv" --data-binary @api/spec/fixtures/cartola.csv  localhost:3000/imports/movements
curl -H "Authorization: Bearer $API_TOKEN" -H "Content-Type: text/csv" --data-binary @api/spec/fixtures/facturas.csv localhost:3000/imports/invoices
curl -X POST -H "Authorization: Bearer $API_TOKEN" localhost:3000/reconciliations
curl -H "Authorization: Bearer $API_TOKEN" "localhost:3000/matches?status=sugerida"
curl -X POST -H "Authorization: Bearer $API_TOKEN" localhost:3000/matches/1/confirm
curl -H "Authorization: Bearer $API_TOKEN" localhost:3000/collections
```

Sin `API_TOKEN` configurado, **ninguna** petición entra (falla cerrado).

## Pruebas

```bash
cd api && bundle exec rspec     # 65 ejemplos
```

- `spec/services/parity_spec.rb`: con los mismos CSV de ejemplo, el motor Ruby da los **mismos calces, tipos, puntajes, estados, razones y saldos** que el núcleo TypeScript (`spec/fixtures/ts_parity.json` se generó corriendo el `reconcile()` original).
- Unitarias del motor (RUT, montos, referencias, ambigüedad, grupos, parciales, notas de crédito) y de importación (duplicados, cargos, filas malas).
- De API: autenticación, confirmación 1↔1, doble confirmación, rechazo, cobranza, informe y bitácora.

CI (GitHub Actions): rspec, rubocop, brakeman y bundler-audit con Postgres 16.

Más detalle: [docs/decisiones.md](docs/decisiones.md) y [docs/api.md](docs/api.md).
