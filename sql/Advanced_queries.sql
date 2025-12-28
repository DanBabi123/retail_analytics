-- ============================================
-- Drop views if they exist
-- ============================================

DROP VIEW IF EXISTS v_top_customers;
DROP VIEW IF EXISTS v_monthly_revenue_trend;
DROP VIEW IF EXISTS v_best_selling_products;
DROP VIEW IF EXISTS v_customer_segmentation;
DROP VIEW IF EXISTS v_inventory_status;
DROP VIEW IF EXISTS v_payment_method_performance;
DROP VIEW IF EXISTS v_cohort_analysis;
DROP VIEW IF EXISTS v_product_profitability;
DROP VIEW IF EXISTS v_shipping_performance;
DROP VIEW IF EXISTS v_customer_churn;
DROP VIEW IF EXISTS v_quarterly_performance;
DROP VIEW IF EXISTS v_category_monthly_revenue;

-- ============================================
-- 1. Top Customers with Ranking
-- ============================================

CREATE VIEW v_top_customers AS
SELECT
    ROW_NUMBER() OVER (ORDER BY lifetime_value DESC) AS row_num,
    RANK() OVER (ORDER BY lifetime_value DESC) AS rnk,
    DENSE_RANK() OVER (ORDER BY lifetime_value DESC) AS dense_rnk,
    customer_name,
    email,
    customer_segment,
    total_orders,
    ROUND(lifetime_value,2) AS lifetime_value,
    ROUND(avg_order_value,2) AS avg_order_value
FROM (
    SELECT
        c.customer_id,
        CONCAT(c.first_name,' ',c.last_name) AS customer_name,
        c.email,
        c.customer_segment,
        COUNT(DISTINCT o.order_id) AS total_orders,
        SUM(p.amount) AS lifetime_value,
        AVG(p.amount) AS avg_order_value
    FROM customers c
    JOIN orders o ON c.customer_id = o.customer_id
    JOIN payments p ON o.order_id = p.order_id
    WHERE p.payment_status = 'Completed'
    GROUP BY c.customer_id, c.first_name, c.last_name, c.email, c.customer_segment
) t;

-- ============================================
-- 2. Monthly Revenue Trend
-- ============================================

CREATE VIEW v_monthly_revenue_trend AS
SELECT
    month_label,
    total_orders,
    ROUND(monthly_revenue,2) AS monthly_revenue,
    ROUND(LAG(monthly_revenue) OVER (ORDER BY month_key),2) AS previous_month_revenue,
    ROUND(monthly_revenue - LAG(monthly_revenue) OVER (ORDER BY month_key),2) AS revenue_change,
    ROUND(
        (monthly_revenue - LAG(monthly_revenue) OVER (ORDER BY month_key)) /
        NULLIF(LAG(monthly_revenue) OVER (ORDER BY month_key),0) * 100, 2
    ) AS growth_rate_percent
FROM (
    SELECT
        DATE_FORMAT(o.order_date,'%Y-%m') AS month_label,
        DATE_FORMAT(o.order_date,'%Y-%m-01') AS month_key,
        COUNT(DISTINCT o.order_id) AS total_orders,
        SUM(p.amount) AS monthly_revenue
    FROM orders o
    JOIN payments p ON o.order_id = p.order_id
    WHERE p.payment_status='Completed'
    GROUP BY month_label, month_key
) m;

-- ============================================
-- 3. Best Selling Products by Category
-- ============================================

CREATE VIEW v_best_selling_products AS
SELECT
    p.category,
    p.product_id,
    p.product_name,
    p.brand,
    p.price,
    SUM(oi.quantity) AS total_units_sold,
    SUM(oi.line_total) AS total_revenue,
    ROUND(AVG(oi.unit_price),2) AS avg_selling_price,
    COUNT(DISTINCT oi.order_id) AS number_of_orders,
    RANK() OVER (PARTITION BY p.category ORDER BY SUM(oi.quantity) DESC) AS rank_in_category
FROM products p
JOIN order_items oi ON p.product_id = oi.product_id
GROUP BY p.category, p.product_id, p.product_name, p.brand, p.price;

-- ============================================
-- 4. Customer Segmentation
-- ============================================

CREATE VIEW v_customer_segmentation AS
SELECT
    customer_name,
    customer_segment,
    order_count,
    ROUND(total_spent,2) AS total_spent,
    last_order_date,
    days_since_last_order,
    CASE
        WHEN days_since_last_order <= 30 THEN 'Active'
        WHEN days_since_last_order <= 90 THEN 'At Risk'
        WHEN days_since_last_order <= 180 THEN 'Churning'
        ELSE 'Churned'
    END AS customer_status
FROM (
    SELECT
        c.customer_id,
        CONCAT(c.first_name,' ',c.last_name) AS customer_name,
        c.customer_segment,
        COUNT(DISTINCT o.order_id) AS order_count,
        SUM(p.amount) AS total_spent,
        MAX(o.order_date) AS last_order_date,
        DATEDIFF(CURDATE(), MAX(o.order_date)) AS days_since_last_order
    FROM customers c
    LEFT JOIN orders o ON c.customer_id = o.customer_id
    LEFT JOIN payments p ON o.order_id = p.order_id AND p.payment_status='Completed'
    GROUP BY c.customer_id, c.first_name, c.last_name, c.customer_segment
) t;

-- ============================================
-- 5. Inventory Status
-- ============================================

CREATE VIEW v_inventory_status AS
SELECT
    p.product_id,
    p.product_name,
    p.category,
    p.brand,
    p.stock_quantity,
    p.reorder_level,
    p.price,
    CASE
        WHEN p.stock_quantity = 0 THEN 'OUT OF STOCK'
        WHEN p.stock_quantity <= p.reorder_level THEN 'CRITICAL'
        WHEN p.stock_quantity <= p.reorder_level*1.5 THEN 'LOW'
        ELSE 'GOOD'
    END AS stock_status
FROM products p
WHERE p.is_active = 1;

-- ============================================
-- 6. Payment Method Performance
-- ============================================

CREATE VIEW v_payment_method_performance AS
SELECT
    payment_method,
    payment_status,
    COUNT(*) AS transaction_count,
    ROUND(SUM(amount),2) AS total_amount,
    ROUND(AVG(amount),2) AS avg_transaction,
    ROUND(SUM(processing_fee),2) AS total_fees
FROM payments
GROUP BY payment_method, payment_status;

-- ============================================
-- 7. Cohort Analysis
-- ============================================

CREATE VIEW v_cohort_analysis AS
SELECT
    DATE_FORMAT(c.registration_date,'%Y-%m') AS cohort,
    COUNT(DISTINCT c.customer_id) AS cohort_size
FROM customers c
GROUP BY cohort;

-- ============================================
-- 8. Product Profitability
-- ============================================

CREATE VIEW v_product_profitability AS
SELECT
    p.product_id,
    p.product_name,
    p.category,
    p.brand,
    p.price AS selling_price,
    p.cost AS unit_cost,
    p.price - p.cost AS profit_per_unit,
    ROUND((p.price - p.cost)/p.price*100,2) AS profit_margin_percent,
    COALESCE(SUM(oi.quantity),0) AS total_units_sold,
    COALESCE(SUM(oi.line_total),0) AS total_revenue,
    COALESCE(SUM(oi.quantity*p.cost),0) AS total_cost,
    COALESCE(SUM(oi.line_total)-SUM(oi.quantity*p.cost),0) AS total_profit
FROM products p
LEFT JOIN order_items oi ON p.product_id = oi.product_id
GROUP BY p.product_id, p.product_name, p.category, p.brand, p.price, p.cost;

-- ============================================
-- 9. Shipping Performance
-- ============================================

CREATE VIEW v_shipping_performance AS
SELECT
    o.shipping_method,
    COUNT(*) AS total_deliveries,
    ROUND(AVG(DATEDIFF(o.actual_delivery,o.order_date)),1) AS avg_delivery_days,
    MIN(DATEDIFF(o.actual_delivery,o.order_date)) AS min_delivery_days,
    MAX(DATEDIFF(o.actual_delivery,o.order_date)) AS max_delivery_days
FROM orders o
JOIN payments p ON o.order_id = p.order_id
WHERE o.actual_delivery IS NOT NULL
AND p.payment_status='Completed'
GROUP BY o.shipping_method;

-- ============================================
-- 10. Customer Churn
-- ============================================

CREATE VIEW v_customer_churn AS
SELECT
    CONCAT(c.first_name,' ',c.last_name) AS customer_name,
    c.email,
    c.customer_segment,
    COUNT(o.order_id) AS total_orders,
    MAX(o.order_date) AS last_order_date,
    DATEDIFF(CURDATE(), MAX(o.order_date)) AS days_since_last_order
FROM customers c
LEFT JOIN orders o ON c.customer_id=o.customer_id
GROUP BY c.customer_id, c.first_name, c.last_name, c.email, c.customer_segment;

-- ============================================
-- 11. Quarterly Performance
-- ============================================

CREATE VIEW v_quarterly_performance AS
SELECT
    CONCAT(YEAR(o.order_date),'-Q',QUARTER(o.order_date)) AS quarter_label,
    COUNT(DISTINCT o.order_id) AS total_orders,
    COUNT(DISTINCT o.customer_id) AS unique_customers,
    ROUND(SUM(p.amount),2) AS total_revenue,
    ROUND(AVG(p.amount),2) AS avg_order_value
FROM orders o
JOIN payments p ON o.order_id=p.order_id
WHERE p.payment_status='Completed'
GROUP BY YEAR(o.order_date), QUARTER(o.order_date);

-- ============================================
-- 12. Category Monthly Revenue (Pivot Style)
-- ============================================

CREATE VIEW v_category_monthly_revenue AS
SELECT
    DATE_FORMAT(o.order_date,'%Y-%m') AS month,
    SUM(CASE WHEN p.category='Electronics' THEN oi.line_total ELSE 0 END) AS electronics_revenue,
    SUM(CASE WHEN p.category='Clothing' THEN oi.line_total ELSE 0 END) AS clothing_revenue,
    SUM(CASE WHEN p.category='Home & Kitchen' THEN oi.line_total ELSE 0 END) AS home_kitchen_revenue,
    SUM(CASE WHEN p.category='Sports' THEN oi.line_total ELSE 0 END) AS sports_revenue,
    SUM(CASE WHEN p.category='Health' THEN oi.line_total ELSE 0 END) AS health_revenue,
    SUM(CASE WHEN p.category='Accessories' THEN oi.line_total ELSE 0 END) AS accessories_revenue,
    SUM(CASE WHEN p.category='Office' THEN oi.line_total ELSE 0 END) AS office_revenue,
    SUM(oi.line_total) AS total_revenue
FROM products p
JOIN order_items oi ON p.product_id=oi.product_id
JOIN orders o ON oi.order_id=o.order_id
GROUP BY month;
