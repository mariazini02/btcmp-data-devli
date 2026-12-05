# Semana 8 · Clase 16 · Tarea – Gráfico en Metabase

## 1. KPI elegido
**Clientes nuevos por mes**: cantidad de clientes que hicieron su primer pedido en cada mes.

## 2. Query (Metabase, schema `northwind_olap`)

```sql
-- KPI: clientes nuevos por mes (Northwind)
-- Un cliente es "nuevo" en el mes de su primer pedido
WITH primera_compra AS (
    SELECT
        customer_id,
        MIN(order_date) AS primera_fecha
    FROM northwind_olap.fact_sales
    GROUP BY customer_id
),
meses AS (
    SELECT generate_series(
        DATE_TRUNC('month', MIN(order_date)),
        DATE_TRUNC('month', MAX(order_date)),
        INTERVAL '1 month'
    )::date AS mes
    FROM northwind_olap.fact_sales
)
SELECT
    m.mes,
    COUNT(p.customer_id) AS clientes_nuevos
FROM meses m
LEFT JOIN primera_compra p
       ON DATE_TRUNC('month', p.primera_fecha) = m.mes
GROUP BY m.mes
ORDER BY m.mes;
```

## 3. Pregunta y gráfico
**Pregunta:** ¿Cómo evolucionó la captación de clientes nuevos a lo largo del tiempo?
**Gráfico:** Línea.

![Clientes nuevos por mes](clase_16_grafico.png)

## 4. Justificación
Elegí un gráfico de líneas porque la pregunta es cómo evolucionó la captación de clientes nuevos en el tiempo, y la línea muestra esa tendencia mes a mes de un vistazo. Un número (KPI) solo daría el total (89 clientes) sin mostrar la evolución, y una torta no sirve porque los meses no son partes de un todo que se quieran comparar. El gráfico muestra que la mayoría de los clientes entró en el segundo semestre de 1996 (67 de 89) y que desde 1997 casi no hay altas: la empresa vive de sus clientes recurrentes.