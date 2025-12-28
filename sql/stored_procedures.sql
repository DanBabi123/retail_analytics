DELIMITER $$

-- =====================================
-- FUNCTION: calculate_order_total
-- =====================================
DROP FUNCTION IF EXISTS calculate_order_total$$
CREATE FUNCTION calculate_order_total(p_order_id INT)
RETURNS DECIMAL(10,2)
DETERMINISTIC
BEGIN
    DECLARE v_total DECIMAL(10,2);

    SELECT IFNULL(SUM(line_total), 0)
    INTO v_total
    FROM order_items
    WHERE order_id = p_order_id;

    RETURN v_total;
END$$

-- =====================================
-- FUNCTION: get_customer_order_count
-- =====================================
DROP FUNCTION IF EXISTS get_customer_order_count$$
CREATE FUNCTION get_customer_order_count(p_customer_id INT)
RETURNS INT
DETERMINISTIC
BEGIN
    DECLARE v_count INT;

    SELECT COUNT(*)
    INTO v_count
    FROM orders
    WHERE customer_id = p_customer_id;

    RETURN v_count;
END$$

-- =====================================
-- FUNCTION: check_product_availability
-- =====================================
DROP FUNCTION IF EXISTS check_product_availability$$
CREATE FUNCTION check_product_availability(p_product_id INT, p_quantity INT)
RETURNS BOOLEAN
DETERMINISTIC
BEGIN
    DECLARE v_stock INT;

    SELECT stock_quantity
    INTO v_stock
    FROM products
    WHERE product_id = p_product_id;

    RETURN (v_stock >= p_quantity);
END$$

-- =====================================
-- PROCEDURE: update_product_stock
-- =====================================
DROP PROCEDURE IF EXISTS update_product_stock$$
CREATE PROCEDURE update_product_stock(
    IN p_product_id INT,
    IN p_quantity INT,
    IN p_operation VARCHAR(10)
)
BEGIN
    IF p_operation = 'DECREASE' THEN

        UPDATE products
        SET stock_quantity = stock_quantity - p_quantity,
            updated_at = CURRENT_TIMESTAMP
        WHERE product_id = p_product_id
          AND stock_quantity >= p_quantity;

        IF ROW_COUNT() = 0 THEN
            SIGNAL SQLSTATE '45000'
            SET MESSAGE_TEXT = 'Insufficient stock';
        END IF;

    ELSEIF p_operation = 'INCREASE' THEN

        UPDATE products
        SET stock_quantity = stock_quantity + p_quantity,
            updated_at = CURRENT_TIMESTAMP
        WHERE product_id = p_product_id;

    ELSE
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Invalid operation';
    END IF;
END$$

-- =====================================
-- PROCEDURE: process_refund
-- =====================================
DROP PROCEDURE IF EXISTS process_refund$$
CREATE PROCEDURE process_refund(
    IN p_order_id INT,
    IN p_refund_reason TEXT
)
BEGIN
    DECLARE v_payment_id INT DEFAULT NULL;

    SELECT payment_id
    INTO v_payment_id
    FROM payments
    WHERE order_id = p_order_id
      AND payment_status = 'Completed'
    LIMIT 1;

    IF v_payment_id IS NULL THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'No completed payment found';
    END IF;

    UPDATE payments
    SET payment_status = 'Refunded',
        updated_at = CURRENT_TIMESTAMP
    WHERE payment_id = v_payment_id;

    UPDATE orders
    SET order_status = 'Returned',
        order_notes = CONCAT(IFNULL(order_notes,''), ' | Refund: ', p_refund_reason),
        updated_at = CURRENT_TIMESTAMP
    WHERE order_id = p_order_id;

    UPDATE products p
    JOIN order_items oi ON p.product_id = oi.product_id
    SET p.stock_quantity = p.stock_quantity + oi.quantity,
        p.updated_at = CURRENT_TIMESTAMP
    WHERE oi.order_id = p_order_id;
END$$

-- =====================================
-- FUNCTION: get_monthly_revenue
-- =====================================
DROP FUNCTION IF EXISTS get_monthly_revenue$$
CREATE FUNCTION get_monthly_revenue(p_year INT, p_month INT)
RETURNS DECIMAL(10,2)
DETERMINISTIC
BEGIN
    DECLARE v_revenue DECIMAL(10,2);

    SELECT IFNULL(SUM(amount),0)
    INTO v_revenue
    FROM payments
    WHERE payment_status = 'Completed'
      AND YEAR(payment_date) = p_year
      AND MONTH(payment_date) = p_month;

    RETURN v_revenue;
END$$

-- =====================================
-- FUNCTION: calculate_customer_segment
-- =====================================
DROP FUNCTION IF EXISTS calculate_customer_segment$$
CREATE FUNCTION calculate_customer_segment(p_customer_id INT)
RETURNS VARCHAR(20)
DETERMINISTIC
BEGIN
    DECLARE v_value DECIMAL(10,2);
    DECLARE v_segment VARCHAR(20);

    SELECT IFNULL(SUM(p.amount),0)
    INTO v_value
    FROM orders o
    JOIN payments p ON o.order_id = p.order_id
    WHERE o.customer_id = p_customer_id
      AND p.payment_status = 'Completed';

    IF v_value >= 1000 THEN
        SET v_segment = 'VIP';
    ELSEIF v_value >= 500 THEN
        SET v_segment = 'Premium';
    ELSE
        SET v_segment = 'Standard';
    END IF;

    RETURN v_segment;
END$$

-- =====================================
-- PROCEDURE: update_customer_segments
-- =====================================
DROP PROCEDURE IF EXISTS update_customer_segments$$
CREATE PROCEDURE update_customer_segments()
BEGIN
    DECLARE done INT DEFAULT 0;
    DECLARE v_customer_id INT;

    DECLARE cur CURSOR FOR
        SELECT customer_id FROM customers;

    DECLARE CONTINUE HANDLER FOR NOT FOUND SET done = 1;

    OPEN cur;
    read_loop: LOOP
        FETCH cur INTO v_customer_id;
        IF done = 1 THEN
            LEAVE read_loop;
        END IF;

        UPDATE customers
        SET customer_segment = calculate_customer_segment(v_customer_id),
            updated_at = CURRENT_TIMESTAMP
        WHERE customer_id = v_customer_id;
    END LOOP;
    CLOSE cur;
END$$

-- =====================================
-- FUNCTION: calculate_shipping_cost
-- =====================================
DROP FUNCTION IF EXISTS calculate_shipping_cost$$
CREATE FUNCTION calculate_shipping_cost(
    p_shipping_method VARCHAR(20),
    p_total_weight DECIMAL(8,2)
)
RETURNS DECIMAL(10,2)
DETERMINISTIC
BEGIN
    DECLARE v_base DECIMAL(10,2);
    DECLARE v_rate DECIMAL(10,2);

    IF p_shipping_method = 'Standard' THEN
        SET v_base = 5; SET v_rate = 2;
    ELSEIF p_shipping_method = 'Express' THEN
        SET v_base = 15; SET v_rate = 5;
    ELSEIF p_shipping_method = 'Overnight' THEN
        SET v_base = 25; SET v_rate = 8;
    ELSE
        SET v_base = 5; SET v_rate = 2;
    END IF;

    RETURN v_base + (p_total_weight * v_rate);
END$$

-- =====================================
-- PROCEDURE: generate_low_stock_report
-- =====================================
DROP PROCEDURE IF EXISTS generate_low_stock_report$$
CREATE PROCEDURE generate_low_stock_report()
BEGIN
    SELECT product_id, product_name, category,
           stock_quantity, reorder_level
    FROM products
    WHERE stock_quantity <= reorder_level
      AND is_active = TRUE
    ORDER BY stock_quantity;
END$$

DELIMITER ;
