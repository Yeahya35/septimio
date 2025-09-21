#!/usr/bin/env bash
set -euo pipefail

# Usage:
#   ./init_septimio.sh                # module path = "septimio"
#   ./init_septimio.sh github.com/you/septimio
MODULE_PATH="${1:-septimio}"

echo "→ Creating folders…"
mkdir -p cmd/api cmd/migrate
mkdir -p internal/{config,db,models,repository,service,dto,validation,mappers,router,middleware,auth,observability}
mkdir -p api
mkdir -p database/migrations
mkdir -p deployments/k8s
mkdir -p scripts

# --- go.mod ---
if [ ! -f go.mod ]; then
  echo "→ Initializing go.mod for module: ${MODULE_PATH}"
  go mod init "${MODULE_PATH}"
fi

echo "→ Adding dependencies (gin, gorm, validator, bcrypt)…"
go get github.com/gin-gonic/gin \
       gorm.io/gorm \
       gorm.io/driver/postgres \
       github.com/go-playground/validator/v10 \
       golang.org/x/crypto/bcrypt

# --- cmd/api/main.go ---
cat > cmd/api/main.go <<'EOF'
package main

import (
	"log"

	"github.com/gin-gonic/gin"

	"septimio/internal/db"
	"septimio/internal/repository"
	"septimio/internal/router"
	"septimio/internal/service"
)

func main() {
	gdb := db.MustOpen()

	// Run automigrations
	if err := db.AutoMigrate(gdb); err != nil {
		log.Fatalf("migrate error: %v", err)
	}

	// Wire repos & services
	userRepo := repository.NewUserRepository(gdb)
	userSvc := service.NewUserService(gdb, userRepo)

	// Router
	r := gin.Default()
	router.Register(r, userSvc)

	log.Println("listening :8080")
	if err := r.Run(":8080"); err != nil {
		log.Fatal(err)
	}
}
EOF

# --- cmd/migrate/main.go ---
cat > cmd/migrate/main.go <<'EOF'
package main

import (
	"log"

	"septimio/internal/db"
)

func main() {
	gdb := db.MustOpen()
	if err := db.AutoMigrate(gdb); err != nil {
		log.Fatal(err)
	}
	log.Println("migrations applied")
}
EOF

# --- internal/db/gorm.go ---
cat > internal/db/gorm.go <<'EOF'
package db

import (
	"log"
	"os"
	"time"

	"gorm.io/driver/postgres"
	"gorm.io/gorm"
	"gorm.io/gorm/logger"
)

func MustOpen() *gorm.DB {
	dsn := os.Getenv("DATABASE_URL")
	if dsn == "" {
		// local dev default
		dsn = "postgres://postgres:postgres@127.0.0.1:5432/septimio?sslmode=disable"
	}
	lg := logger.New(log.New(os.Stdout, "", log.LstdFlags), logger.Config{
		SlowThreshold: 200 * time.Millisecond,
		LogLevel:      logger.Warn,
	})
	db, err := gorm.Open(postgres.Open(dsn), &gorm.Config{Logger: lg})
	if err != nil {
		log.Fatalf("db open error: %v", err)
	}
	if sqlDB, err := db.DB(); err == nil {
		sqlDB.SetMaxOpenConns(20)
		sqlDB.SetMaxIdleConns(5)
		sqlDB.SetConnMaxLifetime(30 * time.Minute)
	}
	return db
}
EOF

# --- internal/db/migrate.go ---
cat > internal/db/migrate.go <<'EOF'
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
EOF

# --- internal/models/user.go ---
cat > internal/models/user.go <<'EOF'
package models

import "time"

type User struct {
	ID        uint      `gorm:"primaryKey"`
	Email     string    `gorm:"uniqueIndex;size:255;not null"`
	Name      string    `gorm:"size:120;not null"`
	Password  string    `gorm:"size:255;not null"`
	CreatedAt time.Time
	UpdatedAt time.Time
}
EOF

# --- internal/repository/user_repository.go ---
cat > internal/repository/user_repository.go <<'EOF'
package repository

import (
	"context"

	"septimio/internal/models"
	"gorm.io/gorm"
)

type UserRepository interface {
	Create(ctx context.Context, u *models.User) error
	FindByEmail(ctx context.Context, email string) (*models.User, error)
}

type userRepo struct{ db *gorm.DB }

func NewUserRepository(db *gorm.DB) UserRepository { return &userRepo{db: db} }

func (r *userRepo) Create(ctx context.Context, u *models.User) error {
	return r.db.WithContext(ctx).Create(u).Error
}
func (r *userRepo) FindByEmail(ctx context.Context, email string) (*models.User, error) {
	var u models.User
	if err := r.db.WithContext(ctx).Where("email = ?", email).First(&u).Error; err != nil {
		return nil, err
	}
	return &u, nil
}
EOF

# --- internal/dto/user_dto.go ---
cat > internal/dto/user_dto.go <<'EOF'
package dto

type CreateUserReq struct {
	Email    string `json:"email" validate:"required,email,max=255"`
	Name     string `json:"name"  validate:"required,min=2,max=120"`
	Password string `json:"password" validate:"required,min=8,max=72"`
}

type UserRes struct {
	ID    uint   `json:"id"`
	Email string `json:"email"`
	Name  string `json:"name"`
}
EOF

# --- internal/validation/validation.go ---
cat > internal/validation/validation.go <<'EOF'
package validation

import "github.com/go-playground/validator/v10"

var v = validator.New()

func Validate(i any) error { return v.Struct(i) }
EOF

# --- internal/mappers/user_mapper.go ---
cat > internal/mappers/user_mapper.go <<'EOF'
package mappers

import (
	"septimio/internal/dto"
	"septimio/internal/models"
)

func UserToRes(u models.User) dto.UserRes {
	return dto.UserRes{ID: u.ID, Email: u.Email, Name: u.Name}
}
EOF

# --- internal/service/user_service.go ---
cat > internal/service/user_service.go <<'EOF'
package service

import (
	"context"
	"errors"

	"golang.org/x/crypto/bcrypt"
	"gorm.io/gorm"

	"septimio/internal/dto"
	"septimio/internal/mappers"
	"septimio/internal/models"
	"septimio/internal/repository"
	"septimio/internal/validation"
)

type UserService interface {
	Create(ctx context.Context, req dto.CreateUserReq) (dto.UserRes, error)
}

type userService struct {
	db   *gorm.DB
	repo repository.UserRepository
}

func NewUserService(db *gorm.DB, repo repository.UserRepository) UserService {
	return &userService{db: db, repo: repo}
}

func (s *userService) Create(ctx context.Context, req dto.CreateUserReq) (dto.UserRes, error) {
	if err := validation.Validate(req); err != nil {
		return dto.UserRes{}, err
	}
	if existing, _ := s.repo.FindByEmail(ctx, req.Email); existing != nil {
		return dto.UserRes{}, errors.New("email already in use")
	}
	hash, _ := bcrypt.GenerateFromPassword([]byte(req.Password), bcrypt.DefaultCost)

	var out dto.UserRes
	err := s.db.Transaction(func(tx *gorm.DB) error {
		u := models.User{Email: req.Email, Name: req.Name, Password: string(hash)}
		if err := s.repo.Create(ctx, &u); err != nil {
			return err
		}
		out = mappers.UserToRes(u)
		return nil
	})
	return out, err
}
EOF

# --- internal/router/router.go ---
cat > internal/router/router.go <<'EOF'
package router

import (
	"net/http"

	"github.com/gin-gonic/gin"

	"septimio/internal/dto"
	"septimio/internal/service"
)

func Register(r *gin.Engine, userSvc service.UserService) {
	r.GET("/health", func(c *gin.Context) { c.JSON(http.StatusOK, gin.H{"ok": true}) })

	g := r.Group("/users")
	g.POST("", func(c *gin.Context) {
		var req dto.CreateUserReq
		if err := c.ShouldBindJSON(&req); err != nil {
			c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
			return
		}
		res, err := userSvc.Create(c.Request.Context(), req)
		if err != nil {
			c.JSON(http.StatusBadRequest, gin.H{"error": err.Error()})
			return
		}
		c.JSON(http.StatusCreated, res)
	})
}
EOF

# --- internal/config/config.go ---
cat > internal/config/config.go <<'EOF'
package config
// add env loading / defaults here as needed
EOF

# --- placeholders ---
touch internal/middleware/.gitkeep
touch internal/auth/.gitkeep
touch internal/observability/.gitkeep

# --- api/openapi.yaml ---
cat > api/openapi.yaml <<'EOF'
openapi: 3.0.3
info:
  title: Septimio API
  version: 0.1.0
paths:
  /health:
    get:
      summary: Health check
      responses:
        '200':
          description: OK
EOF

# --- deployments/docker-compose.yml ---
cat > deployments/docker-compose.yml <<'EOF'
version: "3.9"
services:
  db:
    image: postgis/postgis:15-3.4
    environment:
      POSTGRES_USER: postgres
      POSTGRES_PASSWORD: postgres
      POSTGRES_DB: septimio
    ports: ["5432:5432"]
    volumes:
      - pg_data:/var/lib/postgresql/data
  redis:
    image: redis:7-alpine
    command: ["redis-server", "--appendonly", "yes"]
    ports: ["6379:6379"]
    volumes:
      - redis_data:/data
volumes:
  pg_data:
  redis_data:
EOF

# --- scripts/seed.sh ---
cat > scripts/seed.sh <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
echo "→ Add seed logic here (psql or go run ./cmd/seed)"
EOF

# --- scripts/dev.sh ---
cat > scripts/dev.sh <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
go run ./cmd/api
EOF
chmod +x scripts/*.sh

# --- Makefile ---
cat > Makefile <<'EOF'
.DEFAULT_GOAL := help

help: ## Show help
	@printf "\n\033[1mAvailable commands:\033[0m\n\n"
	@awk 'BEGIN {FS = ":.*##"} /^[a-zA-Z0-9_.-]+:.*##/ {printf "  \033[36m%-18s\033[0m %s\n", $$1, $$2}' $(MAKEFILE_LIST)

up: ## Start docker services (Postgres+Redis)
	docker compose -f deployments/docker-compose.yml up -d

down: ## Stop docker services
	docker compose -f deployments/docker-compose.yml down

run: ## Run API locally
	go run ./cmd/api

migrate: ## Run AutoMigrate via cmd/migrate
	go run ./cmd/migrate
EOF

# Replace septimio placeholders with actual module path
echo "→ Replacing module placeholders with ${MODULE_PATH}…"
grep -rl 'septimio' -- . | xargs sed -i '' -e "s#septimio#${MODULE_PATH}#g"

echo "✅ Septimio scaffold is ready."
echo "Next steps:"
echo "  1) export DATABASE_URL='postgres://postgres:postgres@127.0.0.1:5432/septimio?sslmode=disable'"
echo "  2) make up"
echo "  3) go mod tidy"
echo "  4) make migrate && make run"
