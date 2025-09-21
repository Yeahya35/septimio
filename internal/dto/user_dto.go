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
