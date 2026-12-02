package com.diasmart.springapi.config.security;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.web.cors.CorsConfiguration;
import org.springframework.web.cors.UrlBasedCorsConfigurationSource;
import org.springframework.web.cors.CorsConfigurationSource;

import java.util.List;

@Configuration
public class CorsConfig {

        // Cloud deployment origins, used when app.cors.allowed-origins is not set.
        static final String DEFAULT_ALLOWED_ORIGINS = "http://localhost:5173,"
                        + "https://localhost,"
                        + "https://diasmart.xyz,"
                        + "https://www.diasmart.xyz,"
                        + "https://develop.d3mytahem6dnq5.amplifyapp.com";

        // Comma-separated list; the local profile overrides it
        // (APP_CORS_ALLOWED_ORIGINS). Initialised so `new CorsConfig()` keeps the defaults.
        @Value("${app.cors.allowed-origins:" + DEFAULT_ALLOWED_ORIGINS + "}")
        private List<String> allowedOrigins = List.of(DEFAULT_ALLOWED_ORIGINS.split(","));

        @Bean
        public CorsConfigurationSource corsConfigurationSource() {

                CorsConfiguration configuration = new CorsConfiguration();

                configuration.setAllowedOrigins(allowedOrigins);

                configuration.setAllowedMethods(
                                List.of(
                                                "GET",
                                                "POST",
                                                "PUT",
                                                "PATCH",
                                                "DELETE",
                                                "OPTIONS"));

                configuration.setAllowedHeaders(
                                List.of("*"));

                configuration.setAllowCredentials(true);

                UrlBasedCorsConfigurationSource source = new UrlBasedCorsConfigurationSource();

                source.registerCorsConfiguration(
                                "/**",
                                configuration);

                return source;
        }
}
