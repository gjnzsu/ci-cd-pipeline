package com.example.helloworld;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.Map;

@RestController
public class HelloWorldController {

    @GetMapping("/hello")
    public Map<String, String> hello() {
        return Map.of(
            "message", "Hello, World!",
            "service", "helloworld-service",
            "version", "1.0.0"
        );
    }

    @GetMapping("/")
    public Map<String, String> root() {
        return Map.of("status", "UP");
    }
}
