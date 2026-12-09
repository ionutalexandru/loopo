import { z } from 'zod';

export const rowMarkerSchema = z.object({
    row: z.coerce.number().int().min(1, 'Input must be.'),
    name: z
        .string()
        .trim()
        .min(5, 'Input must be at least 5 characters.')
        .max(80, 'Input must be 80 characters or less.'),
    description: z
        .string()
        .trim()
        .max(140, 'Input must be 140 characters or less.')
        .optional(),
});
export type RowMarketDTO = z.infer<typeof rowMarkerSchema>;

export const createRowMarkerSchema = rowMarkerSchema;
export type CreateRowMarkDTO = z.infer<typeof createRowMarkerSchema>;

export const updateRowMarkerSchema = rowMarkerSchema;
export type UpdateRowMarkDTO = z.infer<typeof updateRowMarkerSchema>;
