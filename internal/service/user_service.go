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
