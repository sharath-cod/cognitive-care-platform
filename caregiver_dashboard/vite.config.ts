import react from '@vitejs/plugin-react';
import { defineConfig } from 'vitest/config';

// In development, /api is proxied to the backend (so the browser sees one origin, no CORS).
export default defineConfig({
  plugins: [react()],
  build: { rollupOptions: { output: { manualChunks: { recharts: ['recharts'], react: ['react', 'react-dom', 'react-router-dom'] } } } },
  server: {
    port: 5173,
    proxy: {
      '/api': { target: process.env.VITE_BACKEND ?? 'http://localhost:8000', changeOrigin: true, rewrite: (p) => p.replace(/^\/api/, '') },
    },
  },
});
