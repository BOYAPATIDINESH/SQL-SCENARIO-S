
-- DISCOUNT & PROMOTION IMPACT ANALYSIS
-- MySQL 8.0+

-- STEP 1: DATABASE SETUP

DROP DATABASE IF EXISTS promo_demo;
CREATE DATABASE promo_demo;
USE promo_demo;

-- STEP 2: CREATE TABLES

CREATE TABLE customers (
    customer_id INT PRIMARY KEY,
    customer_name VARCHAR(30)
);

CREATE TABLE products (
    product_id INT PRIMARY KEY,
    product_name VARCHAR(30),
    price DECIMAL(10,2),
    cost DECIMAL(10,2)
);

CREATE TABLE promotions (
    promo_id INT PRIMARY KEY,
    promo_name VARCHAR(30),
    start_date DATE,
    end_date DATE
);

CREATE TABLE orders (
    order_id INT PRIMARY KEY,
    customer_id INT,
    order_date DATE,
    promotion_id INT NULL
);

CREATE TABLE order_items (
    order_id INT,
    product_id INT,
    quantity INT,
    unit_price DECIMAL(10,2),
    unit_cost DECIMAL(10,2),
    discount_amount DECIMAL(10,2),
    PRIMARY KEY (order_id, product_id)
);

-- STEP 3: GENERATE NUMBERS FROM 1 TO 160

CREATE TABLE nums (n INT PRIMARY KEY);

INSERT INTO nums (n)
WITH RECURSIVE seq AS (
    SELECT 1 AS n
    UNION ALL
    SELECT n + 1 FROM seq WHERE n < 160
)
SELECT n FROM seq;

-- STEP 4: INSERT 80 CUSTOMERS

INSERT INTO customers
SELECT n, CONCAT('Customer ', n)
FROM nums
WHERE n <= 80;

-- STEP 5: INSERT 50 PRODUCTS

INSERT INTO products
SELECT n, CONCAT('Product ', n),
       100 + n * 10,
       (100 + n * 10) * 0.60
FROM nums
WHERE n <= 50;

-- STEP 6: INSERT PROMOTIONS

INSERT INTO promotions VALUES
(1, 'Summer Sale', '2026-06-01', '2026-06-10'),
(2, 'Independence Sale', '2026-08-10', '2026-08-19'),
(3, 'Diwali Sale', '2026-11-01', '2026-11-10');

-- STEP 7: INSERT REGULAR ORDERS
-- 160 full-price orders
-- Customers 1 to 60
-- These orders are outside promotion periods

INSERT INTO orders (order_id, customer_id, order_date, promotion_id)
SELECT n, MOD(n - 1, 60) + 1,
       DATE_ADD('2026-02-01', INTERVAL MOD(n - 1, 90) DAY),
       NULL
FROM nums;

-- STEP 8: INSERT LAST YEAR PROMOTION ORDERS
-- Same promotion dates in 2025
-- All orders are full-price orders

INSERT INTO orders (order_id, customer_id, order_date, promotion_id)
SELECT 1000 * p.promo_id + n.n,
       MOD(n.n + p.promo_id * 11 - 2, 60) + 1,
       DATE_ADD(DATE_SUB(p.start_date, INTERVAL 1 YEAR),
                INTERVAL MOD(n.n - 1, 10) DAY),
       p.promo_id
FROM promotions p
JOIN nums n
    ON n.n <= CASE
        WHEN p.promo_id = 3 THEN 45
        ELSE 30
    END;

-- STEP 9: INSERT CURRENT YEAR PROMOTION ORDERS
-- Customers 1 to 80
-- More orders than last year

INSERT INTO orders (order_id, customer_id, order_date, promotion_id)
SELECT 10000 * p.promo_id + n.n,
       MOD(n.n + (p.promo_id - 1) * 50 - 1, 80) + 1,
       DATE_ADD(p.start_date, INTERVAL MOD(n.n - 1, 10) DAY),
       p.promo_id
FROM promotions p
JOIN nums n
    ON n.n <= CASE
        WHEN p.promo_id = 3 THEN 60
        ELSE 50
    END;

-- STEP 10: INSERT ORDER ITEMS
-- Every order contains two products
-- Last year and regular orders have full price
-- Current year promotion orders receive discounts

INSERT INTO order_items (
    order_id, product_id, quantity,
    unit_price, unit_cost, discount_amount
)
SELECT o.order_id,
       MOD(o.order_id * 7 + l.n * 13 - 1, 50) + 1,
       1 + l.n,
       pr.price,
       pr.cost,
       CASE
           WHEN o.promotion_id IS NULL THEN 0
           WHEN YEAR(o.order_date) = 2026 THEN
               (1 + l.n) * pr.price *
               CASE o.promotion_id
                   WHEN 1 THEN 0.20
                   WHEN 2 THEN 0.15
                   WHEN 3 THEN 0.10
                   ELSE 0
               END
           ELSE 0
       END
FROM orders o
JOIN nums l ON l.n <= 2
JOIN products pr
    ON pr.product_id = MOD(o.order_id * 7 + l.n * 13 - 1, 50) + 1;

-- STEP 11: CREATE COMMON PROMOTION STATISTICS VIEW
-- yr = 0 means current year
-- yr = 1 means last year

CREATE VIEW promo_stats AS
SELECT p.promo_id,
       p.promo_name,
       y.yr,
       SUM(i.quantity) AS qty,
       SUM(i.quantity * i.unit_price - i.discount_amount) AS revenue,
       SUM(i.quantity * i.unit_price - i.discount_amount)
           / COUNT(DISTINCT o.order_id) AS aov,
       (
           SUM(i.quantity * (i.unit_price - i.unit_cost) - i.discount_amount)
           / NULLIF(SUM(i.quantity * i.unit_price - i.discount_amount), 0)
       ) * 100 AS margin_pct
FROM promotions p
CROSS JOIN (
    SELECT 0 AS yr
    UNION ALL
    SELECT 1 AS yr
) y
JOIN orders o
    ON o.promotion_id = p.promo_id
    AND o.order_date BETWEEN
        DATE_SUB(p.start_date, INTERVAL y.yr YEAR)
        AND DATE_SUB(p.end_date, INTERVAL y.yr YEAR)
JOIN order_items i ON i.order_id = o.order_id
GROUP BY p.promo_id, p.promo_name, y.yr;

-- TASK 1: INCREMENTAL REVENUE AND AOV CHANGE
-- Compare current-year promotion revenue with last year
-- Calculate incremental revenue and AOV difference

SELECT c.promo_name,
       ROUND(c.revenue, 2) AS revenue_now,
       ROUND(l.revenue, 2) AS revenue_last_year,
       ROUND(c.revenue - l.revenue, 2) AS incremental_revenue,
       ROUND(c.aov, 2) AS aov_now,
       ROUND(l.aov, 2) AS aov_last_year,
       ROUND(c.aov - l.aov, 2) AS aov_change
FROM promo_stats c
JOIN promo_stats l
    ON l.promo_id = c.promo_id AND l.yr = 1
WHERE c.yr = 0
ORDER BY c.promo_id;

-- TASK 2: QUANTITY INCREASED BUT PROFIT MARGIN DECREASED
-- Find promotions where quantity increased
-- but profit margin decreased compared with last year

SELECT c.promo_name,
       l.qty AS qty_last_year,
       c.qty AS qty_now,
       ROUND(l.margin_pct, 2) AS margin_last_year,
       ROUND(c.margin_pct, 2) AS margin_now,
       ROUND(c.margin_pct - l.margin_pct, 2) AS margin_change
FROM promo_stats c
JOIN promo_stats l
    ON l.promo_id = c.promo_id AND l.yr = 1
WHERE c.yr = 0
    AND c.qty > l.qty
    AND c.margin_pct < l.margin_pct
ORDER BY c.promo_id;

-- TASK 3: CUSTOMERS WHO ONLY BUY DURING PROMOTIONS
-- Customers must have discounted promotion purchases
-- They must never have purchased at full price
-- They must not have regular non-promotion orders

SELECT c.customer_id,
       c.customer_name
FROM customers c
WHERE EXISTS (
    SELECT 1
    FROM orders o
    JOIN order_items i ON i.order_id = o.order_id
    WHERE o.customer_id = c.customer_id
        AND o.promotion_id IS NOT NULL
        AND i.discount_amount > 0
)
AND NOT EXISTS (
    SELECT 1
    FROM orders o
    JOIN order_items i ON i.order_id = o.order_id
    WHERE o.customer_id = c.customer_id
        AND i.discount_amount = 0
)
AND NOT EXISTS (
    SELECT 1
    FROM orders o
    WHERE o.customer_id = c.customer_id
        AND o.promotion_id IS NULL
)
ORDER BY c.customer_id;

-- YEARLY SUMMARY
-- Calculate total customers, products and revenue per year

SELECT YEAR(o.order_date) AS sales_year,
       COUNT(DISTINCT o.customer_id) AS total_customers,
       COUNT(DISTINCT i.product_id) AS total_products,
       SUM(i.quantity * i.unit_price - i.discount_amount) AS total_revenue
FROM orders o
JOIN order_items i ON i.order_id = o.order_id
GROUP BY YEAR(o.order_date)
ORDER BY sales_year;

-- FINAL DATA VALIDATION

SELECT (SELECT COUNT(*) FROM customers) AS total_customers,
       (SELECT COUNT(*) FROM products) AS total_products,
       (SELECT COUNT(*) FROM promotions) AS total_promotions,
       (SELECT COUNT(*) FROM orders) AS total_orders,
       (SELECT COUNT(*) FROM order_items) AS total_order_items;
