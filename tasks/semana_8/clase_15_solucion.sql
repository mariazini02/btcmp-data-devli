-- ============================================================
-- Semana 8 · Clase 15 · Tarea — Explorar Northwind y armar el modelo estrella (OLAP)
-- Base de datos: northwind (restaurada en la Clase 14)
-- ============================================================

-- ============================================================
-- 1. CONOCER NORTHWIND CON CONSULTAS
-- ============================================================

-- Consulta 1: listar todos los clientes (91 filas)
SELECT *
FROM customers;

-- Consulta 2: nombre de producto y precio unitario (77 filas)
SELECT product_name, unit_price
FROM products;

-- Consulta 3: productos con precio mayor a 50 (7 filas)
SELECT product_name, unit_price
FROM products
WHERE unit_price > 50;

-- Consulta 4: clientes ordenados por país
SELECT company_name, country
FROM customers
ORDER BY country;

-- Consulta 5: cantidad total de pedidos (830)
SELECT COUNT(*) AS total_pedidos
FROM orders;

-- Consulta 6: productos con stock bajo (menos de 10 unidades)
SELECT product_name, units_in_stock
FROM products
WHERE units_in_stock < 10;

-- Consulta 7: JOIN simple — productos y su proveedor
SELECT p.product_name, s.company_name AS proveedor
FROM products p
JOIN suppliers s ON p.supplier_id = s.supplier_id;

-- Consulta 8: JOIN con filtro — productos caros y su categoría
SELECT p.product_name, c.category_name, p.unit_price
FROM products p
JOIN categories c ON p.category_id = c.category_id
WHERE p.unit_price > 50;

-- Consulta 9: JOIN múltiple — pedidos con cliente y empleado
SELECT o.order_id,
       c.company_name AS cliente,
       e.first_name || ' ' || e.last_name AS empleado
FROM orders o
JOIN customers c ON o.customer_id = c.customer_id
JOIN employees e ON o.employee_id = e.employee_id;

-- Consulta 10: JOIN múltiple con filtro — pedidos enviados a Alemania
SELECT c.company_name AS cliente,
       p.product_name,
       od.quantity,
       o.ship_country
FROM orders o
JOIN customers c      ON o.customer_id = c.customer_id
JOIN order_details od ON o.order_id = od.order_id
JOIN products p       ON od.product_id = p.product_id
WHERE o.ship_country = 'Germany';

-- Consulta 11: SELF JOIN — cada empleado y su jefe
-- Con LEFT JOIN aparece también el empleado que no reporta a nadie (jefe = NULL).
SELECT e.first_name || ' ' || e.last_name AS empleado,
       j.first_name || ' ' || j.last_name AS jefe
FROM employees e
LEFT JOIN employees j ON e.reports_to = j.employee_id
ORDER BY jefe, empleado;

-- Consulta 12: la pregunta de negocio — ¿cuánto vendimos por categoría?
-- (hay que recorrer 3 tablas y repetir la fórmula del monto)
SELECT c.category_name,
       ROUND(SUM(od.quantity * od.unit_price * (1 - od.discount))::numeric, 2) AS total_ventas
FROM order_details od
JOIN products p   ON od.product_id = p.product_id
JOIN categories c ON p.category_id = c.category_id
GROUP BY c.category_name
ORDER BY total_ventas DESC;


-- ============================================================
-- 2. PREPARACIÓN: SCHEMA ANALÍTICO
-- ============================================================
-- El DROP permite volver a ejecutar el archivo desde cero
-- (un CTAS falla con "table already exists" si la tabla ya existe).
DROP SCHEMA IF EXISTS northwind_olap CASCADE;
CREATE SCHEMA IF NOT EXISTS northwind_olap;


-- ============================================================
-- 3. TABLA DE HECHOS: fact_sales
-- Granularidad: una fila por línea de pedido (producto dentro de un pedido).
-- El flete (orders.freight) NO se incluye: es un dato por pedido y
-- se sumaría varias veces si se copiara en cada línea.
-- ============================================================
CREATE TABLE northwind_olap.fact_sales AS
SELECT
    od.order_id,
    o.order_date,
    o.customer_id,
    o.employee_id,
    o.ship_via AS shipper_id,
    od.product_id,
    od.quantity,
    od.unit_price,
    od.discount,
    (od.quantity * od.unit_price * (1 - od.discount))::numeric(10,2) AS total_amount
FROM public.order_details od
JOIN public.orders o ON od.order_id = o.order_id;

SELECT * FROM northwind_olap.fact_sales;

-- Validación: el JOIN 1:N no perdió ni duplicó filas (las dos cuentas dan 2155)
SELECT
    (SELECT COUNT(*) FROM public.order_details)      AS lineas_origen,
    (SELECT COUNT(*) FROM northwind_olap.fact_sales) AS lineas_fact;


-- ============================================================
-- 4. DIMENSIONES
-- ============================================================

-- dim_customer: quién compra
CREATE TABLE northwind_olap.dim_customer AS
SELECT
    customer_id,
    company_name,
    contact_name,
    country,
    city,
    region
FROM public.customers;

-- dim_product: qué se vende (desnormaliza products + categories + suppliers)
CREATE TABLE northwind_olap.dim_product AS
SELECT
    p.product_id,
    p.product_name,
    c.category_name,
    s.company_name AS supplier_name
FROM public.products p
LEFT JOIN public.categories c ON p.category_id = c.category_id
LEFT JOIN public.suppliers s  ON p.supplier_id = s.supplier_id;

-- dim_employee: quién vende
CREATE TABLE northwind_olap.dim_employee AS
SELECT
    employee_id,
    first_name,
    last_name,
    title,
    city,
    country
FROM public.employees;

-- dim_shipper: cómo se envía
CREATE TABLE northwind_olap.dim_shipper AS
SELECT
    shipper_id,
    company_name AS shipper_name
FROM public.shippers;

-- dim_date: cuándo ocurre (generada a partir de las fechas reales de las órdenes)
CREATE TABLE northwind_olap.dim_date AS
SELECT DISTINCT
    order_date::date AS date_key,
    EXTRACT(YEAR FROM order_date)::int    AS year,
    EXTRACT(QUARTER FROM order_date)::int AS quarter,
    EXTRACT(MONTH FROM order_date)::int   AS month,
    TO_CHAR(order_date, 'FMMonth')        AS month_name,
    EXTRACT(DAY FROM order_date)::int     AS day,
    EXTRACT(DOW FROM order_date)::int     AS weekday,      -- 0 = domingo ... 6 = sábado
    TO_CHAR(order_date, 'FMDay')          AS weekday_name
FROM public.orders
WHERE order_date IS NOT NULL;

-- Verificación: el northwind_olap tiene las 6 tablas con sus filas
SELECT 'fact_sales'   AS tabla, COUNT(*) AS filas FROM northwind_olap.fact_sales
UNION ALL SELECT 'dim_customer', COUNT(*) FROM northwind_olap.dim_customer
UNION ALL SELECT 'dim_product',  COUNT(*) FROM northwind_olap.dim_product
UNION ALL SELECT 'dim_employee', COUNT(*) FROM northwind_olap.dim_employee
UNION ALL SELECT 'dim_shipper',  COUNT(*) FROM northwind_olap.dim_shipper
UNION ALL SELECT 'dim_date',     COUNT(*) FROM northwind_olap.dim_date;


-- ============================================================
-- 5. CONSULTAS ANALÍTICAS SOBRE EL MODELO ESTRELLA
-- ============================================================

-- Analítica 1: ventas por categoría (la misma pregunta que la consulta 12,
-- ahora con un solo JOIN y el monto ya calculado).
SELECT
    p.category_name,
    SUM(f.total_amount) AS total_sales
FROM northwind_olap.fact_sales f
JOIN northwind_olap.dim_product p ON f.product_id = p.product_id
GROUP BY p.category_name
ORDER BY total_sales DESC;

-- Analítica 2: ventas totales por producto
SELECT
    p.product_name,
    SUM(f.total_amount) AS total_sales
FROM northwind_olap.fact_sales f
JOIN northwind_olap.dim_product p ON f.product_id = p.product_id
GROUP BY p.product_name
ORDER BY total_sales DESC;

-- Analítica 3: ventas por país del cliente
SELECT
    c.country,
    SUM(f.total_amount) AS total_sales
FROM northwind_olap.fact_sales f
JOIN northwind_olap.dim_customer c ON f.customer_id = c.customer_id
GROUP BY c.country
ORDER BY total_sales DESC;

-- Analítica 4: ventas por empleado
SELECT
    e.first_name || ' ' || e.last_name AS employee_name,
    SUM(f.total_amount) AS total_sales,
    COUNT(DISTINCT f.order_id) AS orders_handled
FROM northwind_olap.fact_sales f
JOIN northwind_olap.dim_employee e ON f.employee_id = e.employee_id
GROUP BY employee_name
ORDER BY total_sales DESC;

-- Analítica 5: ventas mensuales
SELECT
    d.year,
    d.month,
    d.month_name,
    SUM(f.total_amount) AS total_sales
FROM northwind_olap.fact_sales f
JOIN northwind_olap.dim_date d ON f.order_date = d.date_key
GROUP BY d.year, d.month, d.month_name
ORDER BY d.year, d.month;

-- Analítica 6: top 10 clientes
SELECT
    c.company_name AS customer,
    SUM(f.total_amount) AS total_sales
FROM northwind_olap.fact_sales f
JOIN northwind_olap.dim_customer c ON f.customer_id = c.customer_id
GROUP BY c.company_name
ORDER BY total_sales DESC
LIMIT 10;

-- Analítica 7: ventas por empresa de envío
SELECT
    s.shipper_name,
    SUM(f.total_amount) AS total_sales,
    COUNT(DISTINCT f.order_id) AS total_orders
FROM northwind_olap.fact_sales f
JOIN northwind_olap.dim_shipper s ON f.shipper_id = s.shipper_id
GROUP BY s.shipper_name
ORDER BY total_sales DESC;