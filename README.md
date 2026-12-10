# BidVerse

A live online auction platform with three roles — **sellers** list products, **hosts** run timed live-bidding rooms, and **buyers** join a waiting room and bid in real time over WebSockets.

## Structure

```
backend/    Spring Boot 4 (Java) REST + STOMP/WebSocket API
frontend/   React 19 + Vite single-page app
infra/aws/  CLI scripts to provision AWS (RDS, S3, ECS Fargate, CloudFront)
```

## How it works

- **Sellers** list products for auction (`Seller` pages/services).
- **Hosts** create rooms, add products, and start the auction (`Host` pages).
- **Buyers** book a room in advance, are pulled into a 90-second waiting room when the host starts, and get marked absent (forfeiting their advance) if they don't join in time.
- Once live, buyers place quick or manual bids; every accepted bid restarts that product's 10-second countdown.
- Real-time state is pushed over STOMP/WebSocket: room-wide updates on `/topic/room/{roomId}` and buyer-specific bid errors on `/topic/room/{roomId}/buyer/{buyerId}`.

## Running locally

**Backend** (Spring Boot, port `8080`):
```bash
cd backend
./mvnw spring-boot:run
```
Run `bidverse/database/auction-waiting-room.sql` once against your database before first start.

**Frontend** (Vite, port `5173`):
```bash
cd frontend
npm install
npm run dev
```
Copy `frontend/.env.example` to `frontend/.env` if your backend URL or default test buyer ID differs from the defaults.

See `frontend/README.md` for a walkthrough of testing a live auction end-to-end.

## Deploying to AWS

`infra/aws/` contains idempotent, ordered shell scripts to provision RDS Postgres, S3 (product images + frontend), ECS Fargate (backend), and CloudFront. See `infra/aws/README.md` for the run order and teardown instructions.

## Hackathon team

We built BidVerse together during a hackathon in Bengaluru.

- [Vigneshv-23](https://github.com/Vigneshv-23)
- [Mohan S](https://github.com/Mohansithaiya)
