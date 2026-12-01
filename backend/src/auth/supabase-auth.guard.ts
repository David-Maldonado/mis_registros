import {
  CanActivate,
  ExecutionContext,
  Injectable,
  UnauthorizedException,
} from '@nestjs/common';
import { Request } from 'express';
import { SupabaseService } from '../supabase/supabase.service';
import { AuthenticatedUser } from './auth.types';

export interface AuthenticatedRequest extends Request {
  user?: AuthenticatedUser;
}

interface CachedAuthUser {
  id: string;
  email: string | null;
  expiresAtMs: number;
}

@Injectable()
export class SupabaseAuthGuard implements CanActivate {
  private static readonly CACHE_TTL_MS = 60_000;
  private static readonly MAX_CACHE_ENTRIES = 500;
  private readonly tokenCache = new Map<string, CachedAuthUser>();

  constructor(private readonly supabaseService: SupabaseService) {}

  async canActivate(context: ExecutionContext): Promise<boolean> {
    const request = context.switchToHttp().getRequest<AuthenticatedRequest>();
    const token = this.extractBearerToken(request);

    if (!token) {
      throw new UnauthorizedException('Token de autenticación requerido.');
    }

    const now = Date.now();
    const cached = this.tokenCache.get(token);
    if (cached && cached.expiresAtMs > now) {
      request.user = {
        id: cached.id,
        email: cached.email,
        accessToken: token,
      };
      return true;
    }

    const { data, error } = await this.supabaseService.getAnonClient().auth.getUser(token);

    if (error || !data.user) {
      this.tokenCache.delete(token);
      throw new UnauthorizedException('Token de autenticación inválido o expirado.');
    }

    const jwtExpMs = this.extractJwtExpiryMs(token);
    const cacheUntil = Math.min(
      now + SupabaseAuthGuard.CACHE_TTL_MS,
      jwtExpMs ?? now + SupabaseAuthGuard.CACHE_TTL_MS,
    );
    if (cacheUntil > now) {
      if (this.tokenCache.size >= SupabaseAuthGuard.MAX_CACHE_ENTRIES) {
        this.tokenCache.clear();
      }
      this.tokenCache.set(token, {
        id: data.user.id,
        email: data.user.email ?? null,
        expiresAtMs: cacheUntil,
      });
    }

    request.user = {
      id: data.user.id,
      email: data.user.email ?? null,
      accessToken: token,
    };

    return true;
  }

  private extractJwtExpiryMs(token: string): number | null {
    try {
      const parts = token.split('.');
      if (parts.length !== 3) return null;
      const payload = JSON.parse(Buffer.from(parts[1], 'base64url').toString('utf8')) as {
        exp?: unknown;
      };
      return typeof payload.exp === 'number' ? payload.exp * 1000 : null;
    } catch {
      return null;
    }
  }

  private extractBearerToken(request: Request): string | null {
    const authHeader = request.headers.authorization;
    if (!authHeader) {
      return null;
    }

    const [scheme, token] = authHeader.split(' ');
    if (scheme?.toLowerCase() !== 'bearer' || !token) {
      return null;
    }

    return token.trim();
  }
}
