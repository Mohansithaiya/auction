package com.example.bidverse.Config;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.CommandLineRunner;
import org.springframework.core.Ordered;
import org.springframework.core.annotation.Order;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Component;

@Component
@Order(Ordered.HIGHEST_PRECEDENCE)
public class BidsConstraintMigration implements CommandLineRunner {

    private static final Logger log = LoggerFactory.getLogger(BidsConstraintMigration.class);

    private final JdbcTemplate jdbcTemplate;

    public BidsConstraintMigration(JdbcTemplate jdbcTemplate) {
        this.jdbcTemplate = jdbcTemplate;
    }

    @Override
    public void run(String... args) {
        Integer exists = jdbcTemplate.queryForObject(
                "SELECT count(*) FROM pg_constraint WHERE conname = 'uq_bids_item_buyer'", Integer.class);
        if (exists != null && exists > 0) {
            return;
        }
        log.info("Adding missing unique constraint uq_bids_item_buyer on bids(auction_item_id, buyer_id)");
        try {
            jdbcTemplate.execute(
                    "ALTER TABLE bids ADD CONSTRAINT uq_bids_item_buyer UNIQUE (auction_item_id, buyer_id)");
        } catch (org.springframework.dao.DataAccessException e) {
            log.error("Failed to add uq_bids_item_buyer constraint (likely duplicate rows in bids) - bidding will keep failing until fixed manually", e);
        }
    }
}
