import { defineWorkspace } from 'vitest/config';

export default defineWorkspace([
  {
    extends: './vite.config.ts',
    test: { name: 'unit', environment: 'jsdom', include: ['src/**/*.test.{ts,tsx}'], setupFiles: ['./src/test/setup.ts'] },
  },
  {
    extends: './vite.config.ts',
    test: {
      name: 'integration',
      environment: 'jsdom',
      include: ['tests/integration/**/*.test.{ts,tsx}'],
      setupFiles: ['./src/test/setup.ts'],
      testTimeout: 30000,
      hookTimeout: 60000,
    },
  },
]);
