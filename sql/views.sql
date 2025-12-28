

-- 1. Customer Lifetime Value
CREATE OR REPLACE VIEW vw_customer_lifetime_value AS
SELECT 
    c.customer_id,
    c.first_name,
    c.last_name,
    c.email,
    c.customer_segment,
    c.registration_date,
    COUNT(DISTINCT o.order_id) AS total_orders,
    COALESCE(SUM(p.amount), 0) AS lifetime_value,
    COALESCE(AVG(p.amount), 0) AS avg_order_value,
    MAX(o.order_date) AS last_order_date,
    DATEDIFF(CURDATE(), MAX(o.order_date)) AS days_since_last_order
FROM customers c
LEFT JOIN orders o 
    ON c.customer_id = o.customer_id
LEFT JOIN payments p 
    ON o.order_id = p.order_id AND p.payment_status = 'Completed'
GROUP BY 
    c.customer_id, c.first_name, c.last_name, 
    c.email, c.customer_segment, c.registration_date;


-- 2. Product Performance
CREATE OR REPLACE VIEW vw_product_performance AS
SELECT 
    p.product_id,
    p.product_name,
    p.category,
    p.subcategory,
    p.brand,
    p.price,
    p.cost,
    p.price - p.cost AS profit_margin,
    ROUND((p.price - p.cost) / p.price * 100, 2) AS profit_margin_percent,
    p.stock_quantity,
    p.reorder_level,
    CASE 
        WHEN p.stock_quantity <= p.reorder_level THEN 'Low Stock'
        WHEN p.stock_quantity <= p.reorder_level * 2 THEN 'Medium Stock'
        ELSE 'Good Stock'
    END AS stock_status,
    COALESCE(SUM(oi.quantity), 0) AS total_units_sold,
    COALESCE(SUM(oi.line_total), 0) AS total_revenue,
    COALESCE(COUNT(DISTINCT oi.order_id), 0) AS number_of_orders
FROM products p
LEFT JOIN order_items oi 
    ON p.product_id = oi.product_id
GROUP BY 
    p.product_id, p.product_name, p.category, 
    p.subcategory, p.brand, p.price, p.cost, 
    p.stock_quantity, p.reorder_level;


-- 3. Daily Sales Summary
CREATE OR REPLACE VIEW vw_daily_sales_summary AS
SELECT 
    DATE(o.order_date) AS sale_date,
    COUNT(DISTINCT o.order_id) AS total_orders,
    COUNT(DISTINCT o.customer_id) AS unique_customers,
    SUM(oi.quantity) AS total_items_sold,
    SUM(oi.line_total) AS gross_revenue,
    SUM(p.processing_fee) AS total_processing_fees,
    SUM(oi.line_total) - SUM(p.processing_fee) AS net_revenue,
    AVG(oi.line_total) AS avg_order_value
FROM orders o
JOIN order_items oi 
    ON o.order_id = oi.order_id
JOIN payments p 
    ON o.order_id = p.order_id AND p.payment_status = 'Completed'
GROUP BY DATE(o.order_date);


-- 4. Monthly Revenue Trend
CREATE OR REPLACE VIEW vw_monthly_revenue_trend AS
SELECT 
    DATE_FORMAT(o.order_date, '%Y-%m-01') AS month,
    DATE_FORMAT(o.order_date, '%Y-%m') AS month_label,
    COUNT(DISTINCT o.order_id) AS total_orders,
    COUNT(DISTINCT o.customer_id) AS unique_customers,
    SUM(p.amount) AS total_revenue,
    AVG(p.amount) AS avg_order_value,
    SUM(p.processing_fee) AS total_fees,
    SUM(p.amount) - SUM(p.processing_fee) AS net_revenue
FROM orders o
JOIN payments p 
    ON o.order_id = p.order_id AND p.payment_status = 'Completed'
GROUP BY 
    DATE_FORMAT(o.order_date, '%Y-%m-01'),
    DATE_FORMAT(o.order_date, '%Y-%m');


-- 5. Payment Analysis
CREATE OR REPLACE VIEW vw_payment_analysis AS
SELECT 
    p.payment_method,
    p.payment_status,
    COUNT(*) AS transaction_count,
    SUM(p.amount) AS total_amount,
    AVG(p.amount) AS avg_transaction_amount,
    SUM(p.processing_fee) AS total_processing_fees,
    ROUND(AVG(p.processing_fee), 2) AS avg_processing_fee,
    ROUND(SUM(p.processing_fee) / SUM(p.amount) * 100, 2) AS fee_percentage
FROM payments p
GROUP BY 
    p.payment_method, p.payment_status;


-- 6. Customer Segmentation Metrics
CREATE OR REPLACE VIEW vw_customer_segmentation_metrics AS
SELECT 
    c.customer_segment,
    COUNT(DISTINCT c.customer_id) AS customer_count,
    COUNT(DISTINCT o.order_id) AS total_orders,
    ROUND(COUNT(DISTINCT o.order_id) / COUNT(DISTINCT c.customer_id), 2) AS avg_orders_per_customer,
    SUM(p.amount) AS total_revenue,
    ROUND(AVG(p.amount), 2) AS avg_order_value,
    ROUND(SUM(p.amount) / COUNT(DISTINCT c.customer_id), 2) AS revenue_per_customer
FROM customers c
LEFT JOIN orders o 
    ON c.customer_id = o.customer_id
LEFT JOIN payments p 
    ON o.order_id = p.order_id AND p.payment_status = 'Completed'
GROUP BY c.customer_segment;


-- 7. Inventory Alerts
CREATE OR REPLACE VIEW vw_inventory_alerts AS
SELECT 
    p.product_id,
    p.product_name,
    p.category,
    p.brand,
    p.stock_quantity,
    p.reorder_level,
    p.stock_quantity - p.reorder_level AS stock_difference,
    CASE 
        WHEN p.stock_quantity = 0 THEN 'OUT OF STOCK'
        WHEN p.stock_quantity <= p.reorder_level THEN 'CRITICAL - REORDER NOW'
        WHEN p.stock_quantity <= p.reorder_level * 1.5 THEN 'LOW - REORDER SOON'
        ELSE 'ADEQUATE'
    END AS alert_level,
    COALESCE(SUM(oi.quantity), 0) AS units_sold_last_30_days
FROM products p
LEFT JOIN order_items oi 
    ON p.product_id = oi.product_id
LEFT JOIN orders o 
    ON oi.order_id = o.order_id
    AND o.order_date >= DATE_SUB(CURDATE(), INTERVAL 30 DAY)
WHERE p.is_active = TRUE
GROUP BY 
    p.product_id, p.product_name, p.category, 
    p.brand, p.stock_quantity, p.reorder_level
HAVING p.stock_quantity <= p.reorder_level * 1.5;


-- 8. Shipping Performance
CREATE OR REPLACE VIEW vw_shipping_performance AS
SELECT 
    o.shipping_method,
    o.order_status,
    COUNT(*) AS order_count,
    AVG(DATEDIFF(o.actual_delivery, o.order_date)) AS avg_delivery_days,
    MIN(DATEDIFF(o.actual_delivery, o.order_date)) AS min_delivery_days,
    MAX(DATEDIFF(o.actual_delivery, o.order_date)) AS max_delivery_days,
    SUM(CASE WHEN o.actual_delivery <= o.estimated_delivery THEN 1 ELSE 0 END) AS on_time_deliveries,
    ROUND(
        SUM(CASE WHEN o.actual_delivery <= o.estimated_delivery THEN 1 ELSE 0 END) 
        / COUNT(*) * 100, 2
    ) AS on_time_percentage
FROM orders o
WHERE o.actual_delivery IS NOT NULL
GROUP BY 
    o.shipping_method, o.order_status;


-- 9. Top Customers by Revenue
CREATE OR REPLACE VIEW vw_top_customers_by_revenue AS
SELECT 
    ROW_NUMBER() OVER (ORDER BY SUM(p.amount) DESC) AS `rank`,
    c.customer_id,
    CONCAT(c.first_name, ' ', c.last_name) AS customer_name,
    c.email,
    c.customer_segment,
    COUNT(DISTINCT o.order_id) AS total_orders,
    SUM(p.amount) AS lifetime_revenue,
    AVG(p.amount) AS avg_order_value,
    MAX(o.order_date) AS last_order_date
FROM customers c
JOIN orders o 
    ON c.customer_id = o.customer_id
JOIN payments p 
    ON o.order_id = p.order_id AND p.payment_status = 'Completed'
GROUP BY 
    c.customer_id, c.first_name, c.last_name, 
    c.email, c.customer_segment;


-- 10. Category Performance
CREATE OR REPLACE VIEW vw_category_performance AS
SELECT 
    p.category,
    COUNT(DISTINCT p.product_id) AS product_count,
    SUM(oi.quantity) AS total_units_sold,
    SUM(oi.line_total) AS total_revenue,
    AVG(oi.line_total) AS avg_sale_value,
    SUM(p.stock_quantity) AS total_inventory,
    ROUND(SUM(oi.line_total) / SUM(oi.quantity), 2) AS avg_price_per_unit
FROM products p
LEFT JOIN order_items oi 
    ON p.product_id = oi.product_id
GROUP BY p.category;

