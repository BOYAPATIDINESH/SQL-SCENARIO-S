
-- CUSTOMER LIFETIME VALUE AND CHURN ANALYSIS
-- MySQL 8.0+

CREATE DATABASE IF NOT EXISTS Customer_Churn_DB;
USE Customer_Churn_DB;

SET @StartDate = '2025-01-01';
SET @EndDate = '2025-12-31';

-- 1. DROP EXISTING TABLES

DROP TABLE IF EXISTS Orders;
DROP TABLE IF EXISTS Customers;

-- 2. CREATE CUSTOMERS TABLE

CREATE TABLE Customers (
    CustomerID INT PRIMARY KEY,
    CustomerName VARCHAR(50),
    City VARCHAR(50),
    RegistrationDate DATE
);

-- 3. CREATE ORDERS TABLE

CREATE TABLE Orders (
    OrderID INT PRIMARY KEY,
    CustomerID INT,
    OrderDate DATE,
    OrderCategory VARCHAR(50),
    OrderAmount DECIMAL(10,2),
    OrderStatus VARCHAR(30),

    FOREIGN KEY (CustomerID)
    REFERENCES Customers(CustomerID)
);

-- 4. INSERT 100 CUSTOMERS

INSERT INTO Customers
(CustomerID, CustomerName, City, RegistrationDate)

WITH RECURSIVE CustomerNumbers AS (
    SELECT 1 AS n

    UNION ALL

    SELECT n + 1
    FROM CustomerNumbers
    WHERE n < 100
)

SELECT
    n,
    CONCAT('Customer_', LPAD(n, 3, '0')),

    CASE MOD(n, 5)
        WHEN 0 THEN 'Hyderabad'
        WHEN 1 THEN 'Bangalore'
        WHEN 2 THEN 'Chennai'
        WHEN 3 THEN 'Mumbai'
        ELSE 'Delhi'
    END,

    DATE_ADD('2024-01-01', INTERVAL MOD(n * 7, 300) DAY)

FROM CustomerNumbers;

-- 5. INSERT 200 ORDERS

INSERT INTO Orders
(OrderID, CustomerID, OrderDate, OrderCategory, OrderAmount, OrderStatus)

WITH RECURSIVE OrderNumbers AS (
    SELECT 1 AS n

    UNION ALL

    SELECT n + 1
    FROM OrderNumbers
    WHERE n < 200
)

SELECT
    n,

    MOD((n - 1) * 37, 80) + 1,

    DATE_ADD(
        @StartDate,
        INTERVAL MOD(n * 17, 365) DAY
    ),

    CASE MOD(n, 7)
        WHEN 0 THEN 'Electronics'
        WHEN 1 THEN 'Fashion'
        WHEN 2 THEN 'Home & Kitchen'
        WHEN 3 THEN 'Books'
        WHEN 4 THEN 'Grocery'
        WHEN 5 THEN 'Beauty'
        ELSE 'Sports'
    END,

    500 + MOD(n * 137, 9500),

    CASE
        WHEN MOD(n, 10) BETWEEN 0 AND 5 THEN 'Completed'
        WHEN MOD(n, 10) IN (6, 7) THEN 'Cancelled'
        WHEN MOD(n, 10) = 8 THEN 'Returned'
        ELSE 'Pending'
    END

FROM OrderNumbers;

-- 6. VERIFY CUSTOMERS

SELECT *
FROM Customers
ORDER BY CustomerID;

-- 7. VERIFY ORDERS

SELECT *
FROM Orders
ORDER BY OrderID;

-- 8. CHECK TOTAL CUSTOMER AND ORDER COUNT

SELECT
    (SELECT COUNT(*) FROM Customers) AS TotalCustomers,
    (SELECT COUNT(*) FROM Orders) AS TotalOrders;

-- 9. ORDER STATUS DISTRIBUTION

SELECT
    OrderStatus,
    COUNT(*) AS TotalOrders
FROM Orders
GROUP BY OrderStatus;

-- 10. ORDER CATEGORY DISTRIBUTION

SELECT
    OrderCategory,
    COUNT(*) AS TotalOrders
FROM Orders
GROUP BY OrderCategory;

-- 11. CUSTOMER LIFETIME VALUE AND CUSTOMER STATUS

WITH CustomerSummary AS (
    SELECT
        c.CustomerID,
        c.CustomerName,
        c.City,

        COUNT(o.OrderID) AS TotalCompletedOrders,

        COALESCE(SUM(o.OrderAmount), 0) AS TotalRevenue,

        MIN(o.OrderDate) AS FirstOrderDate,

        MAX(o.OrderDate) AS LastOrderDate

    FROM Customers c

    LEFT JOIN Orders o
        ON c.CustomerID = o.CustomerID
        AND o.OrderStatus = 'Completed'
        AND o.OrderDate BETWEEN @StartDate AND @EndDate

    GROUP BY
        c.CustomerID,
        c.CustomerName,
        c.City
)

SELECT
    CustomerID,
    CustomerName,
    City,
    TotalCompletedOrders,
    TotalRevenue,
    FirstOrderDate,
    LastOrderDate,

    CASE
        WHEN LastOrderDate IS NULL THEN 'Inactive'

        WHEN LastOrderDate >= DATE_SUB(@EndDate, INTERVAL 90 DAY)
            THEN 'Active'

        WHEN LastOrderDate < DATE_SUB(@EndDate, INTERVAL 180 DAY)
            THEN 'Churned'

        ELSE 'Inactive'
    END AS CustomerStatus

FROM CustomerSummary
ORDER BY CustomerID;

-- 12. MONTHLY NEW CUSTOMER AND RETURNING CUSTOMER REVENUE

WITH RECURSIVE Months AS (
    SELECT DATE('2025-01-01') AS MonthStart

    UNION ALL

    SELECT DATE_ADD(MonthStart, INTERVAL 1 MONTH)
    FROM Months
    WHERE MonthStart < '2025-12-01'
),

FirstPurchase AS (
    SELECT
        CustomerID,
        MIN(OrderDate) AS FirstOrderDate
    FROM Orders
    WHERE OrderStatus = 'Completed'
    GROUP BY CustomerID
),

MonthlyRevenue AS (
    SELECT
        DATE_FORMAT(o.OrderDate, '%Y-%m') AS RevenueMonth,

        SUM(
            CASE
                WHEN DATE_FORMAT(o.OrderDate, '%Y-%m')
                     = DATE_FORMAT(fp.FirstOrderDate, '%Y-%m')
                THEN o.OrderAmount
                ELSE 0
            END
        ) AS NewCustomerRevenue,

        SUM(
            CASE
                WHEN DATE_FORMAT(o.OrderDate, '%Y-%m')
                     <> DATE_FORMAT(fp.FirstOrderDate, '%Y-%m')
                THEN o.OrderAmount
                ELSE 0
            END
        ) AS ReturningCustomerRevenue,

        SUM(o.OrderAmount) AS TotalMonthlyRevenue,

        COUNT(o.OrderID) AS TotalCompletedOrders

    FROM Orders o

    JOIN FirstPurchase fp
        ON o.CustomerID = fp.CustomerID

    WHERE o.OrderStatus = 'Completed'

    GROUP BY DATE_FORMAT(o.OrderDate, '%Y-%m')
)

SELECT
    DATE_FORMAT(m.MonthStart, '%Y-%m') AS ReportMonth,

    COALESCE(mr.NewCustomerRevenue, 0) AS NewCustomerRevenue,

    COALESCE(mr.ReturningCustomerRevenue, 0)
        AS ReturningCustomerRevenue,

    COALESCE(mr.TotalMonthlyRevenue, 0) AS TotalMonthlyRevenue,

    COALESCE(mr.TotalCompletedOrders, 0) AS TotalCompletedOrders

FROM Months m

LEFT JOIN MonthlyRevenue mr
    ON DATE_FORMAT(m.MonthStart, '%Y-%m') = mr.RevenueMonth

ORDER BY m.MonthStart;

-- 13. MONTHLY CUSTOMER STATUS AND CHURNED LIFETIME REVENUE

WITH RECURSIVE Months AS (
    SELECT DATE('2025-01-01') AS MonthStart

    UNION ALL

    SELECT DATE_ADD(MonthStart, INTERVAL 1 MONTH)
    FROM Months
    WHERE MonthStart < '2025-12-01'
),

MonthEnds AS (
    SELECT
        MonthStart,
        LAST_DAY(MonthStart) AS MonthEnd
    FROM Months
),

CustomerMonthlyData AS (
    SELECT
        m.MonthStart,
        m.MonthEnd,
        c.CustomerID,

        MAX(
            CASE
                WHEN o.OrderStatus = 'Completed'
                 AND o.OrderDate <= m.MonthEnd
                THEN o.OrderDate
            END
        ) AS LastOrderDate,

        SUM(
            CASE
                WHEN o.OrderStatus = 'Completed'
                 AND o.OrderDate <= m.MonthEnd
                THEN o.OrderAmount
                ELSE 0
            END
        ) AS LifetimeRevenue

    FROM MonthEnds m

    CROSS JOIN Customers c

    LEFT JOIN Orders o
        ON c.CustomerID = o.CustomerID

    GROUP BY
        m.MonthStart,
        m.MonthEnd,
        c.CustomerID
),

CustomerStatus AS (
    SELECT
        *,

        CASE
            WHEN LastOrderDate IS NULL THEN 'Inactive'

            WHEN LastOrderDate >= DATE_SUB(MonthEnd, INTERVAL 90 DAY)
                THEN 'Active'

            WHEN LastOrderDate < DATE_SUB(MonthEnd, INTERVAL 180 DAY)
                THEN 'Churned'

            ELSE 'Inactive'
        END AS CustomerStatus

    FROM CustomerMonthlyData
)

SELECT
    DATE_FORMAT(MonthStart, '%Y-%m') AS ReportMonth,

    COUNT(CASE WHEN CustomerStatus = 'Active' THEN 1 END)
        AS ActiveCustomers,

    COUNT(CASE WHEN CustomerStatus = 'Inactive' THEN 1 END)
        AS InactiveCustomers,

    COUNT(CASE WHEN CustomerStatus = 'Churned' THEN 1 END)
        AS ChurnedCustomers,

    COALESCE(
        SUM(
            CASE
                WHEN CustomerStatus = 'Churned'
                THEN LifetimeRevenue
                ELSE 0
            END
        ), 0
    ) AS ChurnedLifetimeRevenue

FROM CustomerStatus

GROUP BY MonthStart

ORDER BY MonthStart;

-- 14. AT-RISK CUSTOMERS
-- Active in previous calendar month but no completed order
-- in the current calendar month.

WITH RECURSIVE Months AS (
    SELECT DATE('2025-02-01') AS MonthStart

    UNION ALL

    SELECT DATE_ADD(MonthStart, INTERVAL 1 MONTH)
    FROM Months
    WHERE MonthStart < '2025-12-01'
),

MonthlyActivity AS (
    SELECT
        CustomerID,
        DATE_FORMAT(OrderDate, '%Y-%m') AS ActivityMonth,
        COUNT(*) AS TotalOrders

    FROM Orders

    WHERE OrderStatus = 'Completed'

    GROUP BY
        CustomerID,
        DATE_FORMAT(OrderDate, '%Y-%m')
)

SELECT
    c.CustomerID,
    c.CustomerName,
    c.City,

    DATE_FORMAT(m.MonthStart, '%Y-%m') AS CurrentMonth,

    COALESCE(previous_month.TotalOrders, 0)
        AS PreviousMonthOrders,

    COALESCE(current_month.TotalOrders, 0)
        AS CurrentMonthOrders,

    'At Risk' AS CustomerRiskStatus

FROM Months m

CROSS JOIN Customers c

JOIN MonthlyActivity previous_month
    ON c.CustomerID = previous_month.CustomerID
    AND previous_month.ActivityMonth =
        DATE_FORMAT(DATE_SUB(m.MonthStart, INTERVAL 1 MONTH), '%Y-%m')

LEFT JOIN MonthlyActivity current_month
    ON c.CustomerID = current_month.CustomerID
    AND current_month.ActivityMonth =
        DATE_FORMAT(m.MonthStart, '%Y-%m')

WHERE current_month.CustomerID IS NULL

ORDER BY
    m.MonthStart,
    c.CustomerID;

-- 15. MONTHLY CUSTOMER STATUS REPORT

WITH RECURSIVE Months AS (
    SELECT DATE('2025-01-01') AS MonthStart

    UNION ALL

    SELECT DATE_ADD(MonthStart, INTERVAL 1 MONTH)
    FROM Months
    WHERE MonthStart < '2025-12-01'
),

MonthEnds AS (
    SELECT
        MonthStart,
        LAST_DAY(MonthStart) AS MonthEnd
    FROM Months
),

CustomerActivity AS (
    SELECT
        m.MonthStart,
        m.MonthEnd,
        c.CustomerID,

        MAX(
            CASE
                WHEN o.OrderStatus = 'Completed'
                 AND o.OrderDate <= m.MonthEnd
                THEN o.OrderDate
            END
        ) AS LastOrderDate

    FROM MonthEnds m

    CROSS JOIN Customers c

    LEFT JOIN Orders o
        ON c.CustomerID = o.CustomerID

    GROUP BY
        m.MonthStart,
        m.MonthEnd,
        c.CustomerID
),

CustomerStatus AS (
    SELECT
        MonthStart,
        CustomerID,

        CASE
            WHEN LastOrderDate IS NULL THEN 'Inactive'

            WHEN LastOrderDate >= DATE_SUB(MonthEnd, INTERVAL 90 DAY)
                THEN 'Active'

            WHEN LastOrderDate < DATE_SUB(MonthEnd, INTERVAL 180 DAY)
                THEN 'Churned'

            ELSE 'Inactive'
        END AS Status

    FROM CustomerActivity
)

SELECT
    DATE_FORMAT(MonthStart, '%Y-%m') AS ReportMonth,

    COUNT(CASE WHEN Status = 'Active' THEN 1 END)
        AS ActiveCustomers,

    COUNT(CASE WHEN Status = 'Inactive' THEN 1 END)
        AS InactiveCustomers,

    COUNT(CASE WHEN Status = 'Churned' THEN 1 END)
        AS ChurnedCustomers

FROM CustomerStatus

GROUP BY MonthStart

ORDER BY MonthStart;

-- 16. YEARLY INDIVIDUAL CUSTOMER REPORT
-- Includes total revenue, first and last order dates,
-- customer status and revenue ranking.

WITH CustomerYearlyData AS (
    SELECT
        c.CustomerID,
        c.CustomerName,
        c.City,

        COUNT(o.OrderID) AS TotalCompletedOrders,

        COALESCE(SUM(o.OrderAmount), 0) AS YearlyRevenue,

        MIN(o.OrderDate) AS FirstOrderDate,

        MAX(o.OrderDate) AS LastOrderDate

    FROM Customers c

    LEFT JOIN Orders o
        ON c.CustomerID = o.CustomerID
        AND o.OrderStatus = 'Completed'
        AND o.OrderDate BETWEEN @StartDate AND @EndDate

    GROUP BY
        c.CustomerID,
        c.CustomerName,
        c.City
)

SELECT
    CustomerID,
    CustomerName,
    City,
    TotalCompletedOrders,
    YearlyRevenue,
    FirstOrderDate,
    LastOrderDate,

    DENSE_RANK() OVER (
        ORDER BY YearlyRevenue DESC
    ) AS RevenueRank,

    CASE
        WHEN LastOrderDate IS NULL THEN 'Inactive'

        WHEN LastOrderDate >= DATE_SUB(@EndDate, INTERVAL 90 DAY)
            THEN 'Active'

        WHEN LastOrderDate < DATE_SUB(@EndDate, INTERVAL 180 DAY)
            THEN 'Churned'

        ELSE 'Inactive'
    END AS CustomerStatus

FROM CustomerYearlyData

ORDER BY RevenueRank, CustomerID;

-- 17. YEARLY ORDER CATEGORY ANALYSIS

SELECT
    OrderCategory,

    COUNT(*) AS TotalOrders,

    COUNT(
        CASE
            WHEN OrderStatus = 'Completed' THEN 1
        END
    ) AS CompletedOrders,

    COALESCE(
        SUM(
            CASE
                WHEN OrderStatus = 'Completed'
                THEN OrderAmount
                ELSE 0
            END
        ), 0
    ) AS TotalRevenue

FROM Orders

WHERE OrderDate BETWEEN @StartDate AND @EndDate

GROUP BY OrderCategory

ORDER BY TotalRevenue DESC;

-- 18. YEARLY BUSINESS SUMMARY

WITH CustomerSummary AS (
    SELECT
        c.CustomerID,

        MAX(
            CASE
                WHEN o.OrderStatus = 'Completed'
                THEN o.OrderDate
            END
        ) AS LastOrderDate

    FROM Customers c

    LEFT JOIN Orders o
        ON c.CustomerID = o.CustomerID
        AND o.OrderDate BETWEEN @StartDate AND @EndDate

    GROUP BY c.CustomerID
),

CustomerStatus AS (
    SELECT
        CustomerID,

        CASE
            WHEN LastOrderDate IS NULL THEN 'Inactive'

            WHEN LastOrderDate >= DATE_SUB(@EndDate, INTERVAL 90 DAY)
                THEN 'Active'

            WHEN LastOrderDate < DATE_SUB(@EndDate, INTERVAL 180 DAY)
                THEN 'Churned'

            ELSE 'Inactive'
        END AS Status

    FROM CustomerSummary
)

SELECT
    (SELECT COUNT(*) FROM Customers) AS TotalCustomers,

    COUNT(*) AS TotalOrders,

    SUM(CASE WHEN OrderStatus = 'Completed' THEN 1 ELSE 0 END)
        AS CompletedOrders,

    SUM(CASE WHEN OrderStatus = 'Cancelled' THEN 1 ELSE 0 END)
        AS CancelledOrders,

    SUM(CASE WHEN OrderStatus = 'Returned' THEN 1 ELSE 0 END)
        AS ReturnedOrders,

    SUM(CASE WHEN OrderStatus = 'Pending' THEN 1 ELSE 0 END)
        AS PendingOrders,

    SUM(
        CASE
            WHEN OrderStatus = 'Completed' THEN OrderAmount
            ELSE 0
        END
    ) AS TotalRevenue,

    ROUND(
        SUM(
            CASE
                WHEN OrderStatus = 'Completed' THEN OrderAmount
                ELSE 0
            END
        ) /
        NULLIF(
            SUM(CASE WHEN OrderStatus = 'Completed' THEN 1 ELSE 0 END),
            0
        ),
        2
    ) AS AverageOrderValue,

    (SELECT COUNT(*) FROM CustomerStatus WHERE Status = 'Active')
        AS ActiveCustomers,

    (SELECT COUNT(*) FROM CustomerStatus WHERE Status = 'Inactive')
        AS InactiveCustomers,

    (SELECT COUNT(*) FROM CustomerStatus WHERE Status = 'Churned')
        AS ChurnedCustomers

FROM Orders

WHERE OrderDate BETWEEN @StartDate AND @EndDate;

-- 19. MONTHLY AT-RISK CUSTOMER COUNT

WITH RECURSIVE Months AS (
    SELECT DATE('2025-02-01') AS MonthStart

    UNION ALL

    SELECT DATE_ADD(MonthStart, INTERVAL 1 MONTH)
    FROM Months
    WHERE MonthStart < '2025-12-01'
),

MonthlyActivity AS (
    SELECT
        CustomerID,
        DATE_FORMAT(OrderDate, '%Y-%m') AS ActivityMonth,
        COUNT(*) AS TotalOrders

    FROM Orders

    WHERE OrderStatus = 'Completed'

    GROUP BY
        CustomerID,
        DATE_FORMAT(OrderDate, '%Y-%m')
),

AtRiskCustomers AS (
    SELECT
        m.MonthStart,
        c.CustomerID

    FROM Months m

    CROSS JOIN Customers c

    JOIN MonthlyActivity previous_month
        ON c.CustomerID = previous_month.CustomerID
        AND previous_month.ActivityMonth =
            DATE_FORMAT(DATE_SUB(m.MonthStart, INTERVAL 1 MONTH), '%Y-%m')

    LEFT JOIN MonthlyActivity current_month
        ON c.CustomerID = current_month.CustomerID
        AND current_month.ActivityMonth =
            DATE_FORMAT(m.MonthStart, '%Y-%m')

    WHERE current_month.CustomerID IS NULL
)

SELECT
    DATE_FORMAT(MonthStart, '%Y-%m') AS ReportMonth,

    COUNT(CustomerID) AS TotalAtRiskCustomers

FROM AtRiskCustomers

GROUP BY MonthStart

ORDER BY MonthStart;

-- 20. FINAL OUTPUT COUNTS

SELECT
    'Customers' AS ReportName,
    COUNT(*) AS TotalRows
FROM Customers

UNION ALL

SELECT
    'Orders',
    COUNT(*)
FROM Orders

UNION ALL

SELECT
    'Customer Lifetime Value',
    COUNT(*)
FROM Customers

UNION ALL

SELECT
    'Yearly Customer Report',
    COUNT(*)
FROM Customers

UNION ALL

SELECT
    'Order Category Analysis',
    COUNT(DISTINCT OrderCategory)
FROM Orders;
