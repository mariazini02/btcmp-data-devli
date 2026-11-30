-- ============================================================
-- Semana 7 · Clase 13 · Tarea — SQL avanzado sobre el minimercado
-- Base de datos: minimercado
-- ============================================================

-- Limpieza (permite volver a ejecutar el archivo desde cero)
DROP MATERIALIZED VIEW IF EXISTS mv_ventas_por_mes;
DROP VIEW IF EXISTS vista_stock_bajo;
DROP VIEW IF EXISTS vista_detalle_ventas;

-- Ejercicio 1: vista con una fila por cada producto vendido
CREATE VIEW vista_detalle_ventas AS
SELECT v.id AS venta_id,
       v.fecha,
       c.nombre AS cliente,
       mp.nombre AS metodo_pago,
       p.nombre AS producto,
       pr.nombre AS proveedor,
       vp.cantidad,
       vp.precio_unitario,
       vp.cantidad * vp.precio_unitario AS subtotal
FROM venta_productos vp
JOIN ventas v ON vp.venta_id = v.id
JOIN clientes c ON v.cliente_id = c.id
JOIN metodos_pago mp ON v.metodo_pago_id = mp.id
JOIN productos p ON vp.producto_id = p.id
JOIN proveedores pr ON p.proveedor_id = pr.id;

SELECT * FROM vista_detalle_ventas ORDER BY venta_id LIMIT 10;
-- Ejercicio 2a: total gastado por cada cliente, de mayor a menor
SELECT cliente, SUM(subtotal) AS total_gastado
FROM vista_detalle_ventas
GROUP BY cliente
ORDER BY total_gastado DESC;

-- Ejercicio 2b: productos más vendidos (unidades), de mayor a menor
SELECT producto, SUM(cantidad) AS unidades_vendidas
FROM vista_detalle_ventas
GROUP BY producto
ORDER BY unidades_vendidas DESC;

-- Ejercicio 3: vista de productos con menos de 10 unidades en stock
CREATE VIEW vista_stock_bajo AS
SELECT p.id, p.nombre, p.stock,
       pr.nombre AS proveedor,
       pr.telefono AS telefono_proveedor
FROM productos p
JOIN proveedores pr ON p.proveedor_id = pr.id
WHERE p.stock < 10;

SELECT * FROM vista_stock_bajo ORDER BY stock;

-- Ejercicio 4: vista materializada con ventas por mes
CREATE MATERIALIZED VIEW mv_ventas_por_mes AS
SELECT TO_CHAR(fecha, 'YYYY-MM') AS mes,
       COUNT(*) AS cantidad_ventas,
       SUM(total) AS total_vendido
FROM ventas
GROUP BY TO_CHAR(fecha, 'YYYY-MM');

-- 4a) Consulta inicial
SELECT * FROM mv_ventas_por_mes ORDER BY mes;

-- 4b) Por si el dataset cargó los ids a mano: sincroniza el contador de ventas
SELECT setval(pg_get_serial_sequence('ventas', 'id'), (SELECT MAX(id) FROM ventas));

-- 4c) Insertar una venta nueva
INSERT INTO ventas (cliente_id, metodo_pago_id, fecha, total)
VALUES (1, 1, CURRENT_TIMESTAMP, 1000)
RETURNING id;

-- 4d) ¿Cambió? No: una vista materializada guarda una copia del resultado y no se actualiza sola.
SELECT * FROM mv_ventas_por_mes ORDER BY mes;

-- 4e) Se actualiza con REFRESH
REFRESH MATERIALIZED VIEW mv_ventas_por_mes;

-- 4f) Ahora sí aparece la venta nueva (el mes actual tiene una venta más)
SELECT * FROM mv_ventas_por_mes ORDER BY mes;
-- ============================================================
-- ÍNDICES
-- ============================================================

-- Ejercicio 5: índices existentes en la base
SELECT tablename, indexname, indexdef
FROM pg_indexes
WHERE schemaname = 'public'
ORDER BY tablename, indexname;
-- Respuesta: hay 7 índices, todos creados automáticamente por Postgres:
--   * La clave primaria (id) de clientes, metodos_pago, productos, proveedores y ventas.
--   * La clave primaria compuesta de venta_productos (venta_id, producto_id).
--   * clientes.email, que tiene una restricción UNIQUE.
-- Postgres crea un índice automáticamente para cada PRIMARY KEY (y cada UNIQUE),
-- porque lo necesita para garantizar que no haya valores repetidos.

-- Ejercicio 6: efecto de un índice con 1 millón de filas
DROP TABLE IF EXISTS prueba_indices;

CREATE TABLE prueba_indices AS
SELECT g AS id,
       (random() * 1000)::INT + 1 AS cliente_id,
       DATE '2020-01-01' + (random() * 1500)::INT AS fecha,
       ROUND((random() * 10000)::NUMERIC, 2) AS total
FROM generate_series(1, 1000000) AS g;

ANALYZE prueba_indices;

-- 6a) Sin índice
EXPLAIN ANALYZE SELECT * FROM prueba_indices WHERE cliente_id = 500;

CREATE INDEX idx_prueba_cliente_id ON prueba_indices (cliente_id);

-- 6b) Con índice
EXPLAIN ANALYZE SELECT * FROM prueba_indices WHERE cliente_id = 500;

-- Resultados
-- Sin índice: Execution Time = 713.001 ms, tipo de scan = Parallel Seq Scan
--             (lee toda la tabla: descartó 333001 filas por cada worker para encontrar 997).
-- Con índice: Execution Time = 614.620 ms, tipo de scan = Bitmap Index Scan + Bitmap Heap Scan
--             (usa el índice idx_prueba_cliente_id para ir directo a las filas con cliente_id = 500).

DROP TABLE prueba_indices;

-- Ejercicio 7: índices en el minimercado
CREATE INDEX IF NOT EXISTS idx_ventas_cliente_id ON ventas (cliente_id);
CREATE INDEX IF NOT EXISTS idx_venta_productos_producto_id ON venta_productos (producto_id);
CREATE INDEX IF NOT EXISTS idx_ventas_fecha ON ventas (fecha);

SELECT tablename, indexname, indexdef
FROM pg_indexes
WHERE schemaname = 'public'
  AND indexname IN ('idx_ventas_cliente_id', 'idx_venta_productos_producto_id', 'idx_ventas_fecha')
ORDER BY tablename, indexname;
-- ============================================================
-- FUNCIONES Y PROCEDIMIENTOS
-- ============================================================

-- Ejercicio 8: total gastado por un cliente (0 si nunca compró)
DROP FUNCTION IF EXISTS fn_total_gastado(INT);

CREATE FUNCTION fn_total_gastado(p_cliente_id INT)
RETURNS NUMERIC AS $$
DECLARE
    v_total NUMERIC;
BEGIN
    SELECT COALESCE(SUM(vp.cantidad * vp.precio_unitario), 0)
    INTO v_total
    FROM ventas v
    JOIN venta_productos vp ON vp.venta_id = v.id
    WHERE v.cliente_id = p_cliente_id;

    RETURN v_total;
END;
$$ LANGUAGE plpgsql;

SELECT c.id, c.nombre, fn_total_gastado(c.id) AS total_gastado
FROM clientes c
ORDER BY total_gastado DESC, c.nombre;

-- Ejercicio 9: procedimiento que aumenta los precios de un proveedor
DROP PROCEDURE IF EXISTS sp_aumentar_precios(INT, NUMERIC);

CREATE PROCEDURE sp_aumentar_precios(p_proveedor_id INT, p_porcentaje NUMERIC)
LANGUAGE plpgsql
AS $$
DECLARE
    v_actualizados INT;
BEGIN
    UPDATE productos
    SET precio = ROUND(precio * (1 + p_porcentaje / 100), 2)
    WHERE proveedor_id = p_proveedor_id;

    GET DIAGNOSTICS v_actualizados = ROW_COUNT;
    RAISE NOTICE 'Productos actualizados: %', v_actualizados;
END;
$$;

-- Precios antes
SELECT p.id, p.nombre, p.precio
FROM productos p
JOIN proveedores pr ON pr.id = p.proveedor_id
WHERE pr.nombre = 'Lácteos del Valle'
ORDER BY p.id;

-- Aumento del 10 % 
DO $$
DECLARE
    v_id INT;
BEGIN
    SELECT id INTO v_id FROM proveedores WHERE nombre = 'Lácteos del Valle';
    CALL sp_aumentar_precios(v_id, 10);
END;
$$;

-- Precios después
SELECT p.id, p.nombre, p.precio
FROM productos p
JOIN proveedores pr ON pr.id = p.proveedor_id
WHERE pr.nombre = 'Lácteos del Valle'
ORDER BY p.id;


-- ============================================================
-- TRIGGERS
-- ============================================================

-- Ejercicio 10: descontar el stock después de cada INSERT en venta_productos
DROP TRIGGER IF EXISTS trg_descontar_stock ON venta_productos;
DROP FUNCTION IF EXISTS fn_descontar_stock();

CREATE FUNCTION fn_descontar_stock()
RETURNS TRIGGER AS $$
BEGIN
    UPDATE productos
    SET stock = stock - NEW.cantidad
    WHERE id = NEW.producto_id;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_descontar_stock
AFTER INSERT ON venta_productos
FOR EACH ROW
EXECUTE FUNCTION fn_descontar_stock();

-- Stock de la Leche Entera antes
SELECT id, nombre, stock FROM productos WHERE nombre = 'Leche Entera 1L';

-- Venta nueva (RETURNING id) y, en la misma sentencia, 2 Leche Entera 1L
WITH nueva AS (
    INSERT INTO ventas (cliente_id, metodo_pago_id, fecha, total)
    VALUES (1, 1, CURRENT_TIMESTAMP, 3.00)
    RETURNING id
)
INSERT INTO venta_productos (venta_id, producto_id, cantidad, precio_unitario)
SELECT nueva.id, p.id, 2, p.precio
FROM nueva, productos p
WHERE p.nombre = 'Leche Entera 1L';

-- Stock de la Leche Entera después (debe ser 2 menos)
SELECT id, nombre, stock FROM productos WHERE nombre = 'Leche Entera 1L';

-- Ejercicio 11: intentar agregar el Jamón Cocido 200g (stock 0) a la última venta
-- El bloque DO muestra el resultado en la pestaña Messages sin cortar la ejecución.
DO $$
BEGIN
    INSERT INTO venta_productos (venta_id, producto_id, cantidad, precio_unitario)
    SELECT (SELECT MAX(id) FROM ventas), p.id, 1, p.precio
    FROM productos p
    WHERE p.nombre = 'Jamón Cocido 200g';

    RAISE NOTICE 'La línea se guardó';
EXCEPTION WHEN OTHERS THEN
    RAISE NOTICE 'Error devuelto por Postgres: %', SQLERRM;
END;
$$;


SELECT * FROM venta_productos WHERE venta_id = (SELECT MAX(id) FROM ventas);
SELECT id, nombre, stock FROM productos WHERE nombre = 'Jamón Cocido 200g';

-- Resultado: Postgres devolvió un error de CHECK (productos_stock_check) y la línea NO se
-- guardó en venta_productos.
-- Explicación: el trigger corre dentro del mismo INSERT. Su UPDATE intenta dejar el stock del
-- Jamón en -1, la restricción CHECK (stock >= 0) lo rechaza y Postgres cancela todo el
-- INSERT, incluida la fila en venta_productos. El stock del Jamón sigue en 0.