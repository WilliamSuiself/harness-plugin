export interface AppColorTokens {
  background: string;
  surface: string;
  surfaceSoft: string;
  primary: string;
  secondary: string;
  text: string;
  muted: string;
  border: string;
  userBubble: string;
  assistantBubble: string;
  systemBubble: string;
  danger: string;
}

export interface RadiusTokens {
  card: number;
  pill: number;
  input: number;
}

export const AppColors: AppColorTokens = {
  background: '#F7F9FB',
  surface: '#FFFFFF',
  surfaceSoft: '#EEF4F8',
  primary: '#5D8AA8',
  secondary: '#C8A2C8',
  text: '#17212B',
  muted: '#6B7785',
  border: '#E3EAF0',
  userBubble: '#E4F0F8',
  assistantBubble: '#F1F3F5',
  systemBubble: '#FFF4D8',
  danger: '#C2413D'
};

export const Radius: RadiusTokens = {
  card: 18,
  pill: 999,
  input: 14
};
