package mappers

import (
	"septimio/internal/dto"
	"septimio/internal/models"
)

func UserToRes(u models.User) dto.UserRes {
	return dto.UserRes{ID: u.ID, Email: u.Email, Name: u.Name}
}
