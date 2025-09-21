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
