-- ============================================
-- Drop existing triggers if they exist
-- ============================================

DROP TRIGGER IF EXISTS trg_customers_update_timestamp;
DROP TRIGGER IF EXISTS trg_products_update_timestamp;
DROP TRIGGER IF EXISTS trg_orders_update_timestamp;
DROP TRIGGER IF EXISTS trg_order_items_calculate_total;
DROP TRIGGER IF EXISTS trg_order_items_calculate_total_upd;
DROP TRIGGER IF EXISTS trg_validate_stock;
DROP TRIGGER IF EXISTS trg_update_stock_after_order;
DROP TRIGGER IF EXISTS trg_restore_stock_on_cancellation;
DROP TRIGGER IF EXISTS trg_log_payment_status;
DROP TRIGGER IF EXISTS trg_prevent_negative_stock;
DROP TRIGGER IF EXISTS trg_auto_update_customer_segment;
DROP TRIGGER IF EXISTS trg_auto_update_customer_segment_upd;
DROP TRIGGER IF EXISTS trg_validate_order_dates;
DROP TRIGGER IF EXISTS trg_validate_order_dates_upd;
DROP TRIGGER IF EXISTS trg_send_low_stock_alert;

DELIMITER $$

-- ============================================
-- 1. Auto update updated_at timestamps
-- ============================================

CREATE TRIGGER trg_customers_update_timestamp
BEFORE UPDATE ON customers
FOR EACH ROW
BEGIN
    SET NEW.updated_at = CURRENT_TIMESTAMP;
END$$

CREATE TRIGGER trg_products_update_timestamp
BEFORE UPDATE ON products
FOR EACH ROW
BEGIN
    SET NEW.updated_at = CURRENT_TIMESTAMP;
END$$

CREATE TRIGGER trg_orders_update_timestamp
BEFORE UPDATE ON orders
FOR EACH ROW
BEGIN
    SET NEW.updated_at = CURRENT_TIMESTAMP;
END$$


-- ============================================
-- 2. Calculate line_total in order_items
-- ============================================

CREATE TRIGGER trg_order_items_calculate_total
BEFORE INSERT ON order_items
FOR EACH ROW
BEGIN
    SET NEW.line_total =
        NEW.quantity * NEW.unit_price * (1 - NEW.discount_percent / 100);
END$$

CREATE TRIGGER trg_order_items_calculate_total_upd
BEFORE UPDATE ON order_items
FOR EACH ROW
BEGIN
    SET NEW.line_total =
        NEW.quantity * NEW.unit_price * (1 - NEW.discount_percent / 100);
END$$


-- ============================================
-- 3. Validate stock before order
-- ============================================

CREATE TRIGGER trg_validate_stock
BEFORE INSERT ON order_items
FOR EACH ROW
BEGIN
    DECLARE v_available_stock INT DEFAULT 0;
    DECLARE v_msg VARCHAR(255);

    SELECT stock_quantity
    INTO v_available_stock
    FROM products
    WHERE product_id = NEW.product_id;

    IF v_available_stock < NEW.quantity THEN
        SET v_msg = CONCAT(
            'Insufficient stock for product ID ',
            NEW.product_id,
            '. Available: ',
            v_available_stock,
            ', Requested: ',
            NEW.quantity
        );
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
    END IF;
END$$


-- ============================================
-- 4. Update stock after order
-- ============================================

CREATE TRIGGER trg_update_stock_after_order
AFTER INSERT ON order_items
FOR EACH ROW
BEGIN
    UPDATE products
    SET stock_quantity = stock_quantity - NEW.quantity,
        updated_at = CURRENT_TIMESTAMP
    WHERE product_id = NEW.product_id;
END$$


-- ============================================
-- 5. Restore stock on cancellation / return
-- ============================================

CREATE TRIGGER trg_restore_stock_on_cancellation
AFTER UPDATE ON orders
FOR EACH ROW
BEGIN
    IF NEW.order_status IN ('Cancelled', 'Returned')
       AND OLD.order_status NOT IN ('Cancelled', 'Returned') THEN

        UPDATE products p
        JOIN order_items oi ON p.product_id = oi.product_id
        SET p.stock_quantity = p.stock_quantity + oi.quantity,
            p.updated_at = CURRENT_TIMESTAMP
        WHERE oi.order_id = NEW.order_id;

    END IF;
END$$


-- ============================================
-- 6. Payment audit log table
-- ============================================

CREATE TABLE IF NOT EXISTS payment_audit_log (
    log_id INT AUTO_INCREMENT PRIMARY KEY,
    payment_id INT NOT NULL,
    old_status VARCHAR(20),
    new_status VARCHAR(20),
    changed_by VARCHAR(50) DEFAULT (USER()),
    changed_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
)$$


-- ============================================
-- 7. Log payment status change
-- ============================================

CREATE TRIGGER trg_log_payment_status
AFTER UPDATE ON payments
FOR EACH ROW
BEGIN
    IF OLD.payment_status <> NEW.payment_status THEN
        INSERT INTO payment_audit_log
            (payment_id, old_status, new_status)
        VALUES
            (NEW.payment_id, OLD.payment_status, NEW.payment_status);
    END IF;
END$$


-- ============================================
-- 8. Prevent negative stock
-- ============================================

CREATE TRIGGER trg_prevent_negative_stock
BEFORE UPDATE ON products
FOR EACH ROW
BEGIN
    IF NEW.stock_quantity < 0 THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Stock quantity cannot be negative';
    END IF;
END$$


-- ============================================
-- 9. Validate order dates
-- ============================================

CREATE TRIGGER trg_validate_order_dates
BEFORE INSERT ON orders
FOR EACH ROW
BEGIN
    IF NEW.estimated_delivery IS NOT NULL
       AND NEW.estimated_delivery < DATE(NEW.order_date) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Estimated delivery date cannot be before order date';
    END IF;

    IF NEW.actual_delivery IS NOT NULL
       AND NEW.actual_delivery < DATE(NEW.order_date) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Actual delivery date cannot be before order date';
    END IF;
END$$

CREATE TRIGGER trg_validate_order_dates_upd
BEFORE UPDATE ON orders
FOR EACH ROW
BEGIN
    IF NEW.estimated_delivery IS NOT NULL
       AND NEW.estimated_delivery < DATE(NEW.order_date) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Estimated delivery date cannot be before order date';
    END IF;

    IF NEW.actual_delivery IS NOT NULL
       AND NEW.actual_delivery < DATE(NEW.order_date) THEN
        SIGNAL SQLSTATE '45000'
        SET MESSAGE_TEXT = 'Actual delivery date cannot be before order date';
    END IF;
END$$


-- ============================================
-- 10. Stock alerts table
-- ============================================

CREATE TABLE IF NOT EXISTS stock_alerts (
    alert_id INT AUTO_INCREMENT PRIMARY KEY,
    product_id INT NOT NULL,
    product_name VARCHAR(200),
    stock_quantity INT,
    reorder_level INT,
    alert_message TEXT,
    alert_date TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    is_resolved BOOLEAN DEFAULT FALSE
)$$


-- ============================================
-- 11. Send low stock alert
-- ============================================

CREATE TRIGGER trg_send_low_stock_alert
AFTER UPDATE ON products
FOR EACH ROW
BEGIN
    IF NEW.stock_quantity <= NEW.reorder_level
       AND OLD.stock_quantity > OLD.reorder_level THEN

        INSERT INTO stock_alerts
            (product_id, product_name, stock_quantity,
             reorder_level, alert_message)
        VALUES
            (
                NEW.product_id,
                NEW.product_name,
                NEW.stock_quantity,
                NEW.reorder_level,
                CONCAT(
                    'ALERT: Product "', NEW.product_name,
                    '" (ID: ', NEW.product_id,
                    ') low stock: ', NEW.stock_quantity
                )
            );

    END IF;
END$$


DELIMITER ;
