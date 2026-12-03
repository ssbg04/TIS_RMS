const express = require('express');
const router = express.Router();
const multer = require('multer');
const userController = require('../controllers/userController');
const authController = require('../controllers/authController');
const { authenticateToken, authorizeRoles } = require('../middleware/auth');

const avatarUpload = multer({
    storage: multer.memoryStorage(),
    limits: { fileSize: 5 * 1024 * 1024 },
});

const optionalAvatarUpload = (req, res, next) => {
    if (!req.is('multipart/form-data')) {
        return next();
    }
    avatarUpload.single('avatar')(req, res, (err) => {
        if (err) {
            if (err.code === 'LIMIT_FILE_SIZE') {
                return res.status(400).json({ message: 'Image file size must not exceed 5 MB' });
            }
            return res.status(400).json({ message: err.message || 'Invalid file upload' });
        }
        return next();
    });
};

// All routes require authentication + role guard
router.get('/',                  authenticateToken, authorizeRoles('admin'), userController.getUsers);
router.post('/',                 authenticateToken, authorizeRoles('admin'), userController.createUser);
router.post('/remind-teachers',  authenticateToken, authorizeRoles('admin'), userController.remindTeachers);
router.put('/:id',               authenticateToken, authorizeRoles('admin'), userController.updateUser);
router.post('/:id/avatar',       authenticateToken, authorizeRoles('admin'), optionalAvatarUpload, (req, res) => authController.updateUserAvatar(Number(req.params.id), req, res));
router.put('/:id/reset-password',authenticateToken, authorizeRoles('admin'), userController.resetPassword);
router.put('/:id/status',        authenticateToken, authorizeRoles('admin'), userController.toggleUserStatus);
router.delete('/:id',            authenticateToken, authorizeRoles('admin'), userController.deleteUser);

// Teacher Sections
router.get('/:teacherId/sections', authenticateToken, authorizeRoles('admin', 'teacher'), userController.getTeacherSections);
router.post('/:teacherId/sections',authenticateToken, authorizeRoles('admin'), userController.updateTeacherSections);

// User History (admin only — dashboard access)
router.get('/history', authenticateToken, authorizeRoles('admin'), userController.getUserHistory);

// Email validation via QEV (admin only)
router.post('/validate-email', authenticateToken, authorizeRoles('admin'), userController.validateEmail);

module.exports = router;
