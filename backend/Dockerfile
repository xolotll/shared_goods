# Multi-stage: сборка без внешних зависимостей (только stdlib Go).
FROM golang:1.22-alpine AS build
WORKDIR /src
COPY go.mod ./
COPY . .
RUN CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o /out/server ./cmd/server

FROM alpine:3.20
# Непривилегированный пользователь.
RUN addgroup -S app && adduser -S -G app -u 10001 app
WORKDIR /app
COPY --from=build /out/server /app/shared-goods-backend
RUN mkdir -p /data && chown app:app /data
USER app
ENV SG_ADDR=:8080 SG_DATA_DIR=/data
EXPOSE 8080
VOLUME /data
ENTRYPOINT ["/app/shared-goods-backend"]
