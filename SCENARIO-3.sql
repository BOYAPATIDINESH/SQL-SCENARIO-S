
-- INVENTORY REORDER & STOCK HEALTH
-- MySQL 8.0+

CREATE DATABASE IF NOT EXISTS inventory_reorder_db;
USE inventory_reorder_db;

-- STEP 1: Remove old objects for fresh practice

DROP PROCEDURE IF EXISTS sp_generate_reorder_list;
DROP VIEW IF EXISTS reorder_suggestions;
DROP TABLE IF EXISTS purchase_requisitions;
DROP TABLE IF EXISTS inventory_movements;
DROP TABLE IF EXISTS products;

-- STEP 2: Create helper numbers table

DROP TEMPORARY TABLE IF EXISTS numbers;

CREATE TEMPORARY TABLE numbers (
    n INT PRIMARY KEY
);

INSERT INTO numbers (n)
SELECT
    ones.n + tens.n * 10 + hundreds.n * 100
FROM
    (SELECT 0 n UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4
     UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL SELECT 8 UNION ALL SELECT 9) ones
CROSS JOIN
    (SELECT 0 n UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4
     UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL SELECT 8 UNION ALL SELECT 9) tens
CROSS JOIN
    (SELECT 0 n UNION ALL SELECT 1 UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4
     UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL SELECT 8 UNION ALL SELECT 9) hundreds;

-- STEP 3: Create products table

CREATE TABLE products (
    product_id INT PRIMARY KEY,
    product_name VARCHAR(100),
    category VARCHAR(50),
    reorder_level INT,
    safety_stock INT
);

-- STEP 4: Insert 200 products

INSERT INTO products
(product_id, product_name, category, reorder_level, safety_stock)

SELECT
    n,
    CONCAT('Product_', LPAD(n, 3, '0')),

    CASE MOD(n, 6)
        WHEN 0 THEN 'Electronics'
        WHEN 1 THEN 'Fashion'
        WHEN 2 THEN 'Home Appliances'
        WHEN 3 THEN 'Furniture'
        WHEN 4 THEN 'Books'
        ELSE 'Accessories'
    END,

    40 + MOD(n, 61),
    20 + MOD(n, 30)

FROM numbers
WHERE n BETWEEN 1 AND 200;

-- STEP 5: Create inventory movements table

CREATE TABLE inventory_movements (
    movement_id BIGINT PRIMARY KEY AUTO_INCREMENT,
    product_id INT,
    movement_type VARCHAR(10),
    qty INT,
    movement_date DATE,

    FOREIGN KEY (product_id)
    REFERENCES products(product_id)
);

-- STEP 6: Generate one year daily sales movements
-- 200 products x 365 days = 73,000 records

INSERT INTO inventory_movements
(product_id, movement_type, qty, movement_date)

SELECT
    p.product_id,
    'OUT',
    1 + MOD(p.product_id + n.n, 8),
    DATE_ADD(
        DATE_SUB(CURDATE(), INTERVAL 364 DAY),
        INTERVAL n.n DAY
    )

FROM products p
CROSS JOIN numbers n
WHERE n.n BETWEEN 0 AND 364;

-- STEP 7: Insert opening stock
-- Opening stock = Annual sales + desired closing stock
-- This keeps generated stock non-negative.

INSERT INTO inventory_movements
(product_id, movement_type, qty, movement_date)

SELECT
    product_id,
    'IN',

    SUM(qty) +
    CASE MOD(product_id, 4)
        WHEN 0 THEN 2
        WHEN 1 THEN 10
        WHEN 2 THEN 30
        ELSE 60
    END,

    DATE_SUB(CURDATE(), INTERVAL 365 DAY)

FROM inventory_movements
WHERE movement_type = 'OUT'
GROUP BY product_id;

-- STEP 8: Check sample data

SELECT COUNT(*) AS total_products
FROM products;

SELECT COUNT(*) AS total_inventory_movements
FROM inventory_movements;

SELECT * FROM products
ORDER BY product_id;

-- STEP 9: Calculate current stock using aggregation

SELECT
    p.product_id,
    p.product_name,
    p.category,

    SUM(
        CASE
            WHEN im.movement_type = 'IN' THEN im.qty
            WHEN im.movement_type = 'OUT' THEN -im.qty
            ELSE 0
        END
    ) AS current_stock,

    p.reorder_level,
    p.safety_stock

FROM products p

JOIN inventory_movements im
    ON p.product_id = im.product_id

GROUP BY
    p.product_id,
    p.product_name,
    p.category,
    p.reorder_level,
    p.safety_stock

ORDER BY current_stock;

-- STEP 10: Calculate last 30 days average daily sales
-- CTE + Window AVG + ROW_NUMBER

WITH daily_sales AS (

    SELECT
        product_id,
        movement_date,
        SUM(qty) AS daily_qty

    FROM inventory_movements

    WHERE movement_type = 'OUT'
      AND movement_date BETWEEN
          DATE_SUB(CURDATE(), INTERVAL 29 DAY)
          AND CURDATE()

    GROUP BY product_id, movement_date

),

sales_window AS (

    SELECT
        product_id,
        movement_date,

        AVG(daily_qty) OVER(
            PARTITION BY product_id
            ORDER BY movement_date
            ROWS BETWEEN 29 PRECEDING AND CURRENT ROW
        ) AS avg_daily_sales,

        ROW_NUMBER() OVER(
            PARTITION BY product_id
            ORDER BY movement_date DESC
        ) AS row_num

    FROM daily_sales

)

SELECT
    product_id,
    ROUND(avg_daily_sales, 2) AS avg_daily_sales

FROM sales_window
WHERE row_num = 1
ORDER BY product_id;

-- STEP 11: Create reorder suggestions view

CREATE OR REPLACE VIEW reorder_suggestions AS

WITH stock_summary AS (

    SELECT
        product_id,

        SUM(
            CASE
                WHEN movement_type = 'IN' THEN qty
                WHEN movement_type = 'OUT' THEN -qty
                ELSE 0
            END
        ) AS current_stock

    FROM inventory_movements
    GROUP BY product_id

),

daily_sales AS (

    SELECT
        product_id,
        movement_date,
        SUM(qty) AS daily_qty

    FROM inventory_movements

    WHERE movement_type = 'OUT'
      AND movement_date BETWEEN
          DATE_SUB(CURDATE(), INTERVAL 29 DAY)
          AND CURDATE()

    GROUP BY product_id, movement_date

),

sales_window AS (

    SELECT
        product_id,

        AVG(daily_qty) OVER(
            PARTITION BY product_id
            ORDER BY movement_date
            ROWS BETWEEN 29 PRECEDING AND CURRENT ROW
        ) AS avg_daily_sales,

        ROW_NUMBER() OVER(
            PARTITION BY product_id
            ORDER BY movement_date DESC
        ) AS row_num

    FROM daily_sales

),

sales_summary AS (

    SELECT
        product_id,
        avg_daily_sales

    FROM sales_window
    WHERE row_num = 1

)

SELECT
    p.product_id,
    p.product_name,
    p.category,

    s.current_stock,
    p.reorder_level,
    p.safety_stock,

    COALESCE(ss.avg_daily_sales, 0) AS avg_daily_sales,

    CEIL(
        GREATEST(
            0,
            GREATEST(
                p.reorder_level,
                p.safety_stock +
                COALESCE(ss.avg_daily_sales, 0) * 30
            ) - s.current_stock
        )
    ) AS suggested_order_qty

FROM products p

JOIN stock_summary s
    ON p.product_id = s.product_id

LEFT JOIN sales_summary ss
    ON p.product_id = ss.product_id

WHERE
    s.current_stock < p.safety_stock

    OR COALESCE(ss.avg_daily_sales, 0) > s.current_stock;

-- STEP 12: Display reorder suggestions

SELECT *
FROM reorder_suggestions
ORDER BY suggested_order_qty DESC;

-- STEP 13: Create purchase requisitions table

CREATE TABLE purchase_requisitions (
    requisition_id BIGINT PRIMARY KEY AUTO_INCREMENT,
    product_id INT,
    suggested_qty INT,
    generated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    status VARCHAR(20) DEFAULT 'Pending',

    FOREIGN KEY (product_id)
    REFERENCES products(product_id)
);

-- STEP 14: Create stored procedure

DELIMITER //

CREATE PROCEDURE sp_generate_reorder_list()

BEGIN

    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        RESIGNAL;
    END;

    START TRANSACTION;

    -- Remove previous pending list

    DELETE FROM purchase_requisitions;

    -- Insert latest reorder suggestions

    INSERT INTO purchase_requisitions
    (product_id, suggested_qty)

    SELECT
        product_id,
        suggested_order_qty

    FROM reorder_suggestions;

    COMMIT;

END //

DELIMITER ;

-- STEP 15: Execute stored procedure

CALL sp_generate_reorder_list();

-- STEP 16: Display final purchase requisitions

SELECT
    pr.requisition_id,
    p.product_name,
    pr.suggested_qty,
    pr.generated_at,
    pr.status

FROM purchase_requisitions pr

JOIN products p
    ON pr.product_id = p.product_id

ORDER BY pr.suggested_qty DESC;

-- STEP 17: Final summary

SELECT
    COUNT(*) AS total_reorder_products,
    SUM(suggested_qty) AS total_units_to_order

FROM purchase_requisitions;
