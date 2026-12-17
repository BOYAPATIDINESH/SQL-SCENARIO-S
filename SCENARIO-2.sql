-- =========================================
-- CUSTOMER LIFETIME VALUE & CHURN ANALYSIS
-- MySQL 8.0+
-- =========================================

-- STEP 1: CREATE DATABASE

CREATE DATABASE IF NOT EXISTS customer_lifetime_churn_db;

USE customer_lifetime_churn_db;

-- STEP 2: DROP OLD TABLES (FOR RE-RUNNING)

DROP TABLE IF EXISTS order_items;
DROP TABLE IF EXISTS orders;
DROP TABLE IF EXISTS products;
DROP TABLE IF EXISTS customers;


-- STEP 3: CREATE CUSTOMERS TABLE

CREATE TABLE customers (
    customer_id INT PRIMARY KEY,
    customer_name VARCHAR(100),
    city VARCHAR(50)
);


-- STEP 4: CREATE PRODUCTS TABLE

CREATE TABLE products (
    product_id INT PRIMARY KEY,
    product_name VARCHAR(100),
    category VARCHAR(50),
    price DECIMAL(10,2)
);


-- STEP 5: CREATE ORDERS TABLE

CREATE TABLE orders (
    order_id INT AUTO_INCREMENT PRIMARY KEY,
    customer_id INT,
    order_date DATE,

    FOREIGN KEY (customer_id)
    REFERENCES customers(customer_id)
);


-- STEP 6: CREATE ORDER ITEMS TABLE

CREATE TABLE order_items (
    item_id INT AUTO_INCREMENT PRIMARY KEY,
    order_id INT,
    product_id INT,
    quantity INT,
    unit_price DECIMAL(10,2),

    FOREIGN KEY (order_id)
    REFERENCES orders(order_id),

    FOREIGN KEY (product_id)
    REFERENCES products(product_id)
);


-- STEP 7: INSERT 50 CUSTOMERS

INSERT INTO customers
(customer_id, customer_name, city)

SELECT
    n,
    CONCAT('Customer_', LPAD(n, 2, '0')),

    CASE MOD(n, 5)
        WHEN 0 THEN 'Hyderabad'
        WHEN 1 THEN 'Bangalore'
        WHEN 2 THEN 'Chennai'
        WHEN 3 THEN 'Mumbai'
        ELSE 'Delhi'
    END

FROM (
    SELECT
        ones.n + tens.n * 10 + 1 AS n
    FROM
        (SELECT 0 n UNION ALL SELECT 1 UNION ALL SELECT 2
         UNION ALL SELECT 3 UNION ALL SELECT 4
         UNION ALL SELECT 5 UNION ALL SELECT 6
         UNION ALL SELECT 7 UNION ALL SELECT 8
         UNION ALL SELECT 9) ones

    CROSS JOIN

        (SELECT 0 n UNION ALL SELECT 1 UNION ALL SELECT 2
         UNION ALL SELECT 3 UNION ALL SELECT 4) tens
) numbers;


-- STEP 8: INSERT 100 PRODUCTS

INSERT INTO products
(product_id, product_name, category, price)

SELECT
    n,
    CONCAT('Product_', LPAD(n, 3, '0')),

    CASE MOD(n, 5)
        WHEN 0 THEN 'Electronics'
        WHEN 1 THEN 'Fashion'
        WHEN 2 THEN 'Home Appliances'
        WHEN 3 THEN 'Books'
        ELSE 'Accessories'
    END,

    100 + MOD(n * 37, 900)

FROM (
    SELECT
        ones.n + tens.n * 10 + 1 AS n
    FROM
        (SELECT 0 n UNION ALL SELECT 1 UNION ALL SELECT 2
         UNION ALL SELECT 3 UNION ALL SELECT 4
         UNION ALL SELECT 5 UNION ALL SELECT 6
         UNION ALL SELECT 7 UNION ALL SELECT 8
         UNION ALL SELECT 9) ones

    CROSS JOIN

        (SELECT 0 n UNION ALL SELECT 1 UNION ALL SELECT 2
         UNION ALL SELECT 3 UNION ALL SELECT 4
         UNION ALL SELECT 5 UNION ALL SELECT 6
         UNION ALL SELECT 7 UNION ALL SELECT 8
         UNION ALL SELECT 9) tens
) numbers;


-- STEP 9: INSERT ORDERS FOR TWO MONTHS

-- January: Customers 1 to 35

-- February: Customers 16 to 50

INSERT INTO orders
(customer_id, order_date)

SELECT
    customer_id,
    DATE_ADD(
        '2025-01-01',
        INTERVAL MOD(customer_id * 3, 27) DAY
    )
FROM customers
WHERE customer_id BETWEEN 1 AND 35

UNION ALL

SELECT
    customer_id,
    DATE_ADD(
        '2025-02-01',
        INTERVAL MOD(customer_id * 5, 27) DAY
    )
FROM customers
WHERE customer_id BETWEEN 16 AND 50;


-- STEP 10: INSERT PRODUCTS INTO EACH ORDER

-- Each order contains 2 different products.

INSERT INTO order_items
(order_id, product_id, quantity, unit_price)

SELECT
    o.order_id,
    p.product_id,

    1 + MOD(o.order_id + s.slot, 3),

    p.price

FROM orders o

CROSS JOIN (
    SELECT 1 AS slot
    UNION ALL
    SELECT 2
) s

JOIN products p
    ON p.product_id =
       MOD(o.order_id * 2 + s.slot * 17 - 1, 100) + 1;


-- STEP 11: VERIFY DATA

-- Check total customers

SELECT COUNT(*) AS Total_Customers
FROM customers;

-- Check total products

SELECT COUNT(*) AS Total_Products
FROM products;

-- Check total orders

SELECT COUNT(*) AS Total_Orders
FROM orders;

-- Check total order items

SELECT COUNT(*) AS Total_Order_Items
FROM order_items;


-- =========================================
-- ORDER-WISE REVENUE REPORT
-- =========================================

-- This query calculates revenue for each order.

SELECT
    o.order_id,
    c.customer_name,
    o.order_date,

    COUNT(DISTINCT oi.product_id) AS Products_Count,

    SUM(oi.quantity * oi.unit_price) AS Order_Revenue

FROM orders o

JOIN customers c
    ON o.customer_id = c.customer_id

JOIN order_items oi
    ON o.order_id = oi.order_id

GROUP BY
    o.order_id,
    c.customer_name,
    o.order_date

ORDER BY
    o.order_date,
    o.order_id;


-- =========================================
-- TASK 1:
-- CUSTOMER-WISE LIFETIME VALUE & CHURN
-- =========================================

-- Calculate:
-- 1. Total Revenue
-- 2. First Order Date
-- 3. Last Order Date
-- 4. Active / Churned Status

SELECT
    c.customer_id,
    c.customer_name,

    COALESCE(
        SUM(oi.quantity * oi.unit_price), 0
    ) AS Total_Revenue,

    MIN(o.order_date) AS First_Order_Date,

    MAX(o.order_date) AS Last_Order_Date,

    CASE
        WHEN MAX(o.order_date) >= '2025-02-01'
            THEN 'Active'

        ELSE 'Churned'
    END AS Customer_Status

FROM customers c

LEFT JOIN orders o
    ON c.customer_id = o.customer_id

LEFT JOIN order_items oi
    ON o.order_id = oi.order_id

GROUP BY
    c.customer_id,
    c.customer_name

ORDER BY
    c.customer_id;


-- =========================================
-- TASK 2:
-- MONTHLY NEW VS RETURNING VS CHURNED
-- =========================================

-- Calculate monthly revenue from:
-- 1. New Customers
-- 2. Returning Customers
-- 3. Churned Customers
-- 4. Previous Month Revenue Lost Due To Churn

WITH months AS (

    SELECT DATE('2025-01-01') AS month_start

    UNION ALL

    SELECT DATE('2025-02-01')

),

customer_month_data AS (

    SELECT
        m.month_start,
        c.customer_id,

        MIN(o.order_date) AS first_order_date,

        SUM(
            CASE
                WHEN o.order_date >= m.month_start
                 AND o.order_date < DATE_ADD(
                     m.month_start, INTERVAL 1 MONTH
                 )
                THEN oi.quantity * oi.unit_price
                ELSE 0
            END
        ) AS current_month_revenue,

        SUM(
            CASE
                WHEN o.order_date >= DATE_SUB(
                     m.month_start, INTERVAL 1 MONTH
                 )
                 AND o.order_date < m.month_start
                THEN oi.quantity * oi.unit_price
                ELSE 0
            END
        ) AS previous_month_revenue

    FROM months m

    CROSS JOIN customers c

    LEFT JOIN orders o
        ON c.customer_id = o.customer_id

    LEFT JOIN order_items oi
        ON o.order_id = oi.order_id

    GROUP BY
        m.month_start,
        c.customer_id

),

classified_customers AS (

    SELECT
        *,

        CASE

            WHEN current_month_revenue > 0
             AND first_order_date >= month_start
                THEN 'New'

            WHEN current_month_revenue > 0
                THEN 'Returning'

            WHEN previous_month_revenue > 0
                THEN 'Churned'

            ELSE 'No Activity'

        END AS customer_type

    FROM customer_month_data

)

SELECT

    month_start,

    COUNT(
        CASE WHEN customer_type = 'New'
        THEN customer_id END
    ) AS New_Customers,

    SUM(
        CASE WHEN customer_type = 'New'
        THEN current_month_revenue ELSE 0 END
    ) AS New_Customer_Revenue,

    COUNT(
        CASE WHEN customer_type = 'Returning'
        THEN customer_id END
    ) AS Returning_Customers,

    SUM(
        CASE WHEN customer_type = 'Returning'
        THEN current_month_revenue ELSE 0 END
    ) AS Returning_Customer_Revenue,

    COUNT(
        CASE WHEN customer_type = 'Churned'
        THEN customer_id END
    ) AS Churned_Customers,

    SUM(
        CASE WHEN customer_type = 'Churned'
        THEN current_month_revenue ELSE 0 END
    ) AS Churned_Current_Month_Revenue,

    SUM(
        CASE WHEN customer_type = 'Churned'
        THEN previous_month_revenue ELSE 0 END
    ) AS Churned_Previous_Month_Revenue_Lost,

    SUM(current_month_revenue) AS Total_Monthly_Revenue

FROM classified_customers

GROUP BY month_start

ORDER BY month_start;


-- =========================================
-- TASK 3:
-- AT-RISK CUSTOMER IDENTIFICATION
-- =========================================

-- Condition:
-- Customers who placed orders in January
-- but did not place any orders in February.

WITH last_month_activity AS (

    SELECT
        o.customer_id,

        SUM(
            oi.quantity * oi.unit_price
        ) AS Last_Month_Revenue

    FROM orders o

    JOIN order_items oi
        ON o.order_id = oi.order_id

    WHERE o.order_date >= '2025-01-01'
      AND o.order_date < '2025-02-01'

    GROUP BY o.customer_id

),

current_month_activity AS (

    SELECT DISTINCT
        customer_id

    FROM orders

    WHERE order_date >= '2025-02-01'
      AND order_date < '2025-03-01'

)

SELECT
    c.customer_id,
    c.customer_name,
    c.city,

    l.Last_Month_Revenue,

    'At Risk' AS Customer_Status

FROM last_month_activity l

JOIN customers c
    ON l.customer_id = c.customer_id

LEFT JOIN current_month_activity cm
    ON l.customer_id = cm.customer_id

WHERE cm.customer_id IS NULL

ORDER BY c.customer_id;


-- =========================================
-- END OF CUSTOMER CHURN PROJECT
-- =========================================
