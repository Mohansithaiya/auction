package com.example.bidverse.Dto;

import java.math.BigDecimal;

public record SellerProductHistory(
        Long productId,
        Long categoryId,
        String categoryName,
        String name,
        String description,
        BigDecimal basePrice,
        String productStatus,
        String imageUrl,
        Long roomId,
        String auctionStatus,
        String dealStatus,
        Long buyerId,
        String buyerName,
        String buyerEmail,
        String buyerPhone
) {
}
