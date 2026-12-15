up:
	docker compose up --build
down:
	docker compose down
logs:
	docker compose logs -f
test:
	bash scripts/run_all_tests.sh
test-backend:
	cd backend && pip install -r requirements-dev.txt && python -m pytest -q
migrate:
	cd backend && alembic upgrade head

mobile-setup:
	bash scripts/bootstrap_mobile.sh
mobile-test:
	cd mobile_app && flutter analyze && flutter test

dashboard-test:
	cd caregiver_dashboard && npm test && npm run typecheck
dashboard-integration:
	bash scripts/run_dashboard_integration.sh
