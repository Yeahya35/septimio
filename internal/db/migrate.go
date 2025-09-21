package db

import (
	"gorm.io/gorm"

	"septimio/internal/models"
)

func AutoMigrate(gdb *gorm.DB) error {
	return gdb.AutoMigrate(
		&models.User{},
	)
}
