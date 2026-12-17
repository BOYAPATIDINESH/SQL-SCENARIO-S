 
-- INVENTORY REORDER & STOCK HEALTH PROJECT
-- MYSQL 8.0+
-- PRODUCTS: 100
-- DURATION: 60 DAYS
 
-- CREATE DATABASE
 
CREATE DATABASE IF NOT EXISTS inventory_reorder_db;
USE inventory_reorder_db;
-- SET PROJECT DATE RANGE
SET @end_date = CURDATE();
SET @start_date = DATE_SUB(@end_date, INTERVAL 59 DAY);
 
-- REMOVE OLD PROCEDURE AND TABLES
 
DROP PROCEDURE IF EXISTS sp_generate_reorder_list;
DROP VIEW IF EXISTS reorder_suggestions;
DROP TABLE IF EXISTS purchase_requisitions;
DROP TABLE IF EXISTS inventory_movements;
DROP TABLE IF EXISTS products;
 
-- CREATE PRODUCTS TABLE
 
CREATE TABLE products (
    product_id INT PRIMARY KEY,
    product_name VARCHAR(100) NOT NULL,
    category VARCHAR(50),
    safety_stock INT NOT NULL
);
 
-- CREATE INVENTORY MOVEMENTS TABLE

CREATE TABLE inventory_movements (
    movement_id INT AUTO_INCREMENT PRIMARY KEY,
    product_id INT NOT NULL,
    movement_type ENUM('IN', 'OUT') NOT NULL,
    quantity INT NOT NULL,
    movement_date DATE NOT NULL,
    FOREIGN KEY (product_id)
    REFERENCES products(product_id),
    INDEX idx_product_date (product_id, movement_date)
);
 
-- GENERATE 100 PRODUCTS
 
INSERT INTO products
    (product_id, product_name, category, safety_stock)
WITH RECURSIVE numbers AS (
    SELECT 1 AS n
    UNION ALL
    SELECT n + 1
    FROM numbers
    WHERE n < 100
)
SELECT
    n,
    CONCAT('Product_', LPAD(n, 3, '0')),
    CASE MOD(n, 5)
        WHEN 0 THEN 'Electronics'
        WHEN 1 THEN 'Fashion'
        WHEN 2 THEN 'Home Appliances'
        WHEN 3 THEN 'Furniture'
        ELSE 'Accessories'
    END,
    15 + MOD(n, 16)
FROM numbers;
 
-- GENERATE OPENING STOCK
-- 100 OPENING IN RECORDS
 
INSERT INTO inventory_movements
    (product_id, movement_type, quantity, movement_date)
SELECT
    product_id,
    'IN',
    (60 * (1 + MOD(product_id, 4)))
    + (5 + MOD(product_id, 40)),
    DATE_SUB(@start_date, INTERVAL 1 DAY)
FROM products;
 
-- GENERATE DAILY OUT MOVEMENTS
-- 100 PRODUCTS X 60 DAYS = 6000 RECORDS
 
INSERT INTO inventory_movements
    (product_id, movement_type, quantity, movement_date)
WITH RECURSIVE dates AS (
    SELECT @start_date AS movement_date
    UNION ALL
    SELECT DATE_ADD(movement_date, INTERVAL 1 DAY)
    FROM dates
    WHERE movement_date < @end_date
)
SELECT
    p.product_id,
    'OUT', 
    1 + MOD(p.product_id, 4),
    d.movement_date
FROM products p
CROSS JOIN dates d;
 
-- CHECK GENERATED DATA

SELECT COUNT(*) AS Total_Products
FROM products;
SELECT
    movement_type,
    COUNT(*) AS Total_Movements
FROM inventory_movements
GROUP BY movement_type;
 
-- TASK 1 COMPLETED:
-- CALCULATE CURRENT STOCK FOR EVERY PRODUCT
-- CURRENT STOCK = TOTAL IN - TOTAL OUT
SELECT
    p.product_id,
    p.product_name,
    COALESCE(
        SUM(
            CASE
                WHEN im.movement_type = 'IN'
                THEN im.quantity
                WHEN im.movement_type = 'OUT'
                THEN -im.quantity
                ELSE 0
            END
        ), 0
    ) AS current_stock
FROM products p
LEFT JOIN inventory_movements im
    ON p.product_id = im.product_id
GROUP BY
    p.product_id,
    p.product_name
ORDER BY p.product_id;
 
-- TASK 2 COMPLETED:
-- IDENTIFY PRODUCTS THAT REQUIRE REORDER
-- CONDITION 1: CURRENT STOCK < SAFETY STOCK
-- CONDITION 2: AVG DAILY SALES FOR LAST 30 DAYS > CURRENT STOCK
 
WITH stock_summary AS (
    SELECT
        p.product_id,
        p.product_name,
        p.safety_stock,
        COALESCE(
            SUM(
                CASE
                    WHEN im.movement_type = 'IN'
                    THEN im.quantity
 
                    WHEN im.movement_type = 'OUT'
                    THEN -im.quantity
                    ELSE 0 
                END 
            ), 0
        ) AS current_stock
    FROM products p
    LEFT JOIN inventory_movements im 
        ON p.product_id = im.product_id
    GROUP BY
        p.product_id,
        p.product_name,
        p.safety_stock
),
 
sales_summary AS (
    SELECT
        product_id,
        SUM(quantity) / 30.0 AS avg_daily_sales
    FROM inventory_movements
    WHERE movement_type = 'OUT'
    AND movement_date >= DATE_SUB(CURDATE(), INTERVAL 29 DAY) 
    AND movement_date <= CURDATE()
    GROUP BY product_id
)
 
SELECT 
    s.product_id,
    s.product_name, 
    s.current_stock, 
    s.safety_stock, 
    COALESCE(ss.avg_daily_sales, 0) AS avg_daily_sales
FROM stock_summary s 
LEFT JOIN sales_summary ss
    ON s.product_id = ss.product_id
WHERE
    s.current_stock < s.safety_stock
    OR COALESCE(ss.avg_daily_sales, 0) > s.current_stock
ORDER BY s.current_stock;
 
-- TASK 3 COMPLETED:
-- CREATE VIEW reorder_suggestions
-- INCLUDE PRODUCT, CURRENT STOCK,
-- AVG DAILY SALES AND SUGGESTED ORDER QUANTITY
 
CREATE OR REPLACE VIEW reorder_suggestions AS
WITH stock_summary AS (
    SELECT
        p.product_id, 
        p.product_name,
        p.safety_stock,
        COALESCE( 
            SUM(
                CASE
                    WHEN im.movement_type = 'IN'
                    THEN im.quantity
                    WHEN im.movement_type = 'OUT'
                    THEN -im.quantity
                    ELSE 0
                END
            ), 0
        ) AS current_stock
    FROM products p
    LEFT JOIN inventory_movements im
        ON p.product_id = im.product_id
    GROUP BY
        p.product_id,
        p.product_name,
        p.safety_stock
),
sales_summary AS (
    SELECT
        product_id,
        SUM(quantity) / 30.0 AS avg_daily_sales
    FROM inventory_movements
    WHERE movement_type = 'OUT'
    AND movement_date >= DATE_SUB(CURDATE(), INTERVAL 29 DAY)
    AND movement_date <= CURDATE() 
    GROUP BY product_id
)
SELECT
    s.product_id,
    s.product_name AS product,
    s.current_stock,
    COALESCE(ss.avg_daily_sales, 0) AS avg_daily_sales,
    CEIL(
        GREATEST(
            (COALESCE(ss.avg_daily_sales, 0) * 30
            + s.safety_stock)
            - s.current_stock,
            0
        )
    ) AS suggested_order_qty
FROM stock_summary s
LEFT JOIN sales_summary ss
    ON s.product_id = ss.product_id
WHERE
    s.current_stock < s.safety_stock
    OR COALESCE(ss.avg_daily_sales, 0) > s.current_stock;
 
-- DISPLAY REORDER SUGGESTIONS
 
SELECT *
FROM reorder_suggestions
ORDER BY suggested_order_qty DESC;
  
-- CREATE PURCHASE REQUISITIONS TABLE
 
CREATE TABLE purchase_requisitions ( 
    requisition_id INT AUTO_INCREMENT PRIMARY KEY,
    product_id INT NOT NULL UNIQUE, 
    suggested_order_qty INT NOT NULL,
    requisition_date DATE NOT NULL,
    FOREIGN KEY (product_id)
    REFERENCES products(product_id)
);
 
-- TASK 4 COMPLETED:
-- CREATE STORED PROCEDURE sp_generate_reorder_list()
-- INSERT SUGGESTED QUANTITIES INTO PURCHASE REQUISITIONS
  
CREATE PROCEDURE sp_generate_reorder_list()
INSERT INTO purchase_requisitions
(
    product_id,
    suggested_order_qty,
    requisition_date 
)
 
SELECT 
    product_id, 
    suggested_order_qty,
    CURDATE() 
FROM reorder_suggestions 
ON DUPLICATE KEY UPDATE
    suggested_order_qty = VALUES(suggested_order_qty), 
    requisition_date = VALUES(requisition_date);
 
-- EXECUTE STORED PROCEDURE
 
CALL sp_generate_reorder_list();
 
-- DISPLAY FINAL PURCHASE REQUISITIONS
 
SELECT
     pr.requisition_id,
    p.product_name,
    pr.suggested_order_qty,
    pr.requisition_date 
FROM purchase_requisitions pr 
JOIN products p
    ON pr.product_id = p.product_id 
ORDER BY pr.suggested_order_qty DESC;
 
-- FINAL PROJECT DATA SUMMARY
 
SELECT
 
    (SELECT COUNT(*)
     FROM products) AS total_products,
 
    (SELECT COUNT(*)
     FROM inventory_movements) AS total_inventory_movements,

    (SELECT COUNT(*)
     FROM purchase_requisitions) AS total_reorder_products;
 
