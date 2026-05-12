CREATE DATABASE mini_social_db;
USE mini_social_db;

-- Bảng Người dùng
CREATE TABLE users (
    user_id INT AUTO_INCREMENT PRIMARY KEY,
    username VARCHAR(50) UNIQUE NOT NULL,
    password VARCHAR(255) NOT NULL,
    email VARCHAR(100) UNIQUE NOT NULL,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP
);

-- Bảng Bài viết
CREATE TABLE posts (
    post_id INT AUTO_INCREMENT PRIMARY KEY,
    user_id INT NOT NULL,
    content TEXT NOT NULL,
    like_count INT DEFAULT 0,
    comment_count INT DEFAULT 0,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (user_id) REFERENCES users(user_id),
    FULLTEXT(content) -- Index phục vụ Chức năng tìm kiếm
);

-- Bảng Bình luận
CREATE TABLE comments (
    comment_id INT AUTO_INCREMENT PRIMARY KEY,
    post_id INT NOT NULL,
    user_id INT NOT NULL,
    content TEXT NOT NULL,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (post_id) REFERENCES posts(post_id),
    FOREIGN KEY (user_id) REFERENCES users(user_id)
);

-- Bảng Lượt thích
CREATE TABLE likes (
    user_id INT NOT NULL,
    post_id INT NOT NULL,
    created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
    PRIMARY KEY (user_id, post_id), -- Ràng buộc mỗi người chỉ like 1 lần/bài
    FOREIGN KEY (user_id) REFERENCES users(user_id),
    FOREIGN KEY (post_id) REFERENCES posts(post_id)
);

-- Bảng Bạn bè
CREATE TABLE friends (
    user_id INT NOT NULL,
    friend_id INT NOT NULL,
    status ENUM('pending', 'accepted') DEFAULT 'pending',
    PRIMARY KEY (user_id, friend_id),
    FOREIGN KEY (user_id) REFERENCES users(user_id),
    FOREIGN KEY (friend_id) REFERENCES users(user_id)
);

CREATE VIEW view_user_info AS
SELECT user_id, username, email, created_at
FROM users;

DELIMITER //
CREATE PROCEDURE sp_add_user(
    IN p_username VARCHAR(50),
    IN p_password VARCHAR(255),
    IN p_email VARCHAR(100)
)
BEGIN
    IF EXISTS (SELECT 1 FROM users WHERE username = p_username OR email = p_email) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Lỗi: Username hoặc Email đã tồn tại!';
    ELSE
        INSERT INTO users (username, password, email) VALUES (p_username, p_password, p_email);
    END IF;
END //
DELIMITER ;

DELIMITER //
-- Tăng lượt like
CREATE TRIGGER tg_after_like_insert AFTER INSERT ON likes
FOR EACH ROW
BEGIN
    UPDATE posts SET like_count = like_count + 1 WHERE post_id = NEW.post_id;
END //

-- Giảm lượt like (có rào chắn giá trị âm)
CREATE TRIGGER tg_after_like_delete AFTER DELETE ON likes
FOR EACH ROW
BEGIN
    UPDATE posts SET like_count = GREATEST(0, like_count - 1) WHERE post_id = OLD.post_id;
END //

-- Tăng/Giảm comment tương tự
CREATE TRIGGER tg_after_comment_insert AFTER INSERT ON comments
FOR EACH ROW
BEGIN
    UPDATE posts SET comment_count = comment_count + 1 WHERE post_id = NEW.post_id;
END //

CREATE TRIGGER tg_after_comment_delete AFTER DELETE ON comments
FOR EACH ROW
BEGIN
    UPDATE posts SET comment_count = GREATEST(0, comment_count - 1) WHERE post_id = OLD.post_id;
END //
DELIMITER ;
DELIMITER //
CREATE PROCEDURE sp_user_activity_report()
BEGIN
    SELECT 
        u.username,
        COUNT(DISTINCT p.post_id) AS total_posts,
        COUNT(DISTINCT l.post_id) AS total_likes_given,
        COUNT(DISTINCT c.comment_id) AS total_comments_made
    FROM users u
    LEFT JOIN posts p ON u.user_id = p.user_id
    LEFT JOIN likes l ON u.user_id = l.user_id
    LEFT JOIN comments c ON u.user_id = c.user_id
    GROUP BY u.user_id;
END //
DELIMITER ;
DELIMITER //
CREATE PROCEDURE sp_delete_user(IN p_user_id INT)
BEGIN
    DECLARE EXIT HANDLER FOR SQLEXCEPTION
    BEGIN
        ROLLBACK;
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Lỗi: Giao dịch thất bại, đã hoàn nguyên dữ liệu!';
    END;

    START TRANSACTION;
        -- 1. Xóa tương tác của user
        DELETE FROM likes WHERE user_id = p_user_id;
        DELETE FROM comments WHERE user_id = p_user_id;
        
        -- 2. Xóa tương tác TRÊN các bài viết của user sắp bị xóa
        DELETE FROM likes WHERE post_id IN (SELECT post_id FROM posts WHERE user_id = p_user_id);
        DELETE FROM comments WHERE post_id IN (SELECT post_id FROM posts WHERE user_id = p_user_id);
        
        -- 3. Xóa bạn bè, bài viết và cuối cùng là user
        DELETE FROM friends WHERE user_id = p_user_id OR friend_id = p_user_id;
        DELETE FROM posts WHERE user_id = p_user_id;
        DELETE FROM users WHERE user_id = p_user_id;
    COMMIT;
END //
DELIMITER ;
DELIMITER //
CREATE TRIGGER tg_before_friend_insert BEFORE INSERT ON friends
FOR EACH ROW
BEGIN
    -- 1. Tự kết bạn
    IF NEW.user_id = NEW.friend_id THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Lỗi: Không thể tự kết bạn với chính mình!';
    END IF;

    -- 2. Lời mời đảo chiều hoặc trùng lặp
    IF EXISTS (
        SELECT 1 FROM friends 
        WHERE (user_id = NEW.user_id AND friend_id = NEW.friend_id)
           OR (user_id = NEW.friend_id AND friend_id = NEW.user_id)
    ) THEN
        SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Lỗi: Mối quan hệ bạn bè đã tồn tại hoặc đang chờ xử lý!';
    END IF;
END //
DELIMITER ;
-- Thêm users
CALL sp_add_user('an_nguyen', 'pass123', 'an@gmail.com');
CALL sp_add_user('binh_le', 'pass456', 'binh@gmail.com');
CALL sp_add_user('cuong_tran', 'pass789', 'cuong@gmail.com');

-- Thêm posts
INSERT INTO posts (user_id, content) VALUES (1, 'Chào mọi người, mình là An!'), (2, 'Hôm nay thời tiết đẹp quá.'), (3, 'Học MySQL rất thú vị.');

-- Test tương tác (Tự động tăng count)
INSERT INTO likes (user_id, post_id) VALUES (1, 2), (3, 2);
INSERT INTO comments (user_id, post_id, content) VALUES (1, 3, 'Đúng vậy bạn ơi!');

-- Kiểm tra kết quả đếm bài viết số 2
SELECT content, like_count FROM posts WHERE post_id = 2; -- Kết quả Like_count phải là 2

-- Test chức năng xóa an toàn
CALL sp_delete_user(2);
SELECT * FROM users WHERE user_id = 2; -- Sẽ không còn dữ liệu