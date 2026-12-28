// Ambient types for `import sql from '../migrations/x.sql?raw'` in tests (Vite returns the file text).
declare module '*.sql?raw' {
  const content: string;
  export default content;
}
