import { DashboardSummary } from './api';

export interface RatingRules {
  prior_mean: number;
  min_votes: Record<string, number>;
  source_weights: Record<string, number>;
  bayesian_m: {
    single_source: number;
    two_sources: number;
    three_plus_sources: number;
  };
  era_curve: {
    decay_rate: number;
    recency_penalty_max: number;
    classic_start_age: number;
    classic_ramp_years: number;
    classic_boost_max: number;
    era_bounds: [number, number] | number[];
  };
}

export type DashboardsList = DashboardSummary[];

export interface EmbedProvider {
  id: string;
  provider: string;
  tier: 'core' | 'extras';
  bias?: 'global' | 'asian-friendly' | 'anime';
  description?: string;
  movieTemplate: string;
  tvTemplate: string;
  sandboxCompatible: boolean;
}

export type SourceDomainsMap = Record<string, string>;

export interface DomainsConfig {
  embed_providers: EmbedProvider[];
  source_domains: SourceDomainsMap;
}