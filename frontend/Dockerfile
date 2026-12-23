
# Stage 1: Build Flutter web application
FROM kwop/flutter:3.50.1 AS builder

WORKDIR /app

COPY pubspec.yaml pubspec.lock ./

RUN flutter pub get

COPY . .

ARG STUDY_HUB_API_BASE_URL=http://localhost:8080/api/v1

RUN flutter build web --release \
    --dart-define=STUDY_HUB_API_BASE_URL=${STUDY_HUB_API_BASE_URL}

# Stage 2: Serve web application using Nginx
FROM nginx:alpine

COPY nginx.conf /etc/nginx/conf.d/default.conf

COPY --from=builder /app/build/web /usr/share/nginx/html

EXPOSE 80

CMD ["nginx", "-g", "daemon off;"]
