package com.example.bidverse.Config;

import com.example.bidverse.Entity.Categories;
import com.example.bidverse.Repository.CategoryRepository;
import org.springframework.boot.CommandLineRunner;
import org.springframework.stereotype.Component;

import java.util.List;

@Component
public class CategorySeeder implements CommandLineRunner {

    private static final List<String> DEFAULT_CATEGORIES = List.of(
            "Electronics",
            "Fashion & Accessories",
            "Home & Garden",
            "Art & Collectibles",
            "Sports & Outdoors",
            "Jewelry & Watches",
            "Vehicles",
            "Other"
    );

    private final CategoryRepository categoryRepository;

    public CategorySeeder(CategoryRepository categoryRepository) {
        this.categoryRepository = categoryRepository;
    }

    @Override
    public void run(String... args) {
        if (categoryRepository.count() > 0) {
            return;
        }
        DEFAULT_CATEGORIES.forEach(name -> {
            Categories category = new Categories();
            category.setName(name);
            categoryRepository.save(category);
        });
    }
}
