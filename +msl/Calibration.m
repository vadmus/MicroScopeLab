classdef Calibration
    % Public values use ASCII units for TIFF and JSON interoperability.
    methods (Static)
        function [names,factor,family] = units()
            % Factors to metres or reciprocal metres.
            names = {'pm','A','nm','um','mm','m','1/A','1/nm','1/um','1/m'};
            factor = [1e-12 1e-10 1e-9 1e-6 1e-3 1 1e10 1e9 1e6 1];
            family = [1 1 1 1 1 1 -1 -1 -1 -1];
        end
        function [factor,kind,unit] = scale(unit)
            unit = strtrim(char(unit));
            unit = strrep(strrep(strrep(unit,'Å','A'),'µ','u'),'μ','u');
            if endsWith(unit,'^-1'), unit = ['1/' unit(1:end-3)]; end
            [names,f,k] = msl.Calibration.units();
            i = find(strcmp(names,unit),1);
            if isempty(i), error('msl:Unit','Unknown unit "%s".',unit); end
            factor = f(i); kind = k(i);
        end
        function c = make(x,y,unit)
            validateattributes(x,{'numeric'},{'real','scalar','finite','positive'});
            validateattributes(y,{'numeric'},{'real','scalar','finite','positive'});
            [~,~,u] = msl.Calibration.scale(unit);
            c = struct('x',double(x),'y',double(y),'unit',u,'source','manual','reference',[]);
        end
        function c = original(m)
            c = struct('x',NaN,'y',NaN,'unit','px','source','unknown','reference',[]);
            try
                b = m.BinaryResult;
                [fx,kx] = msl.Calibration.scale(b.PixelUnitX);
                [fy,ky] = msl.Calibration.scale(b.PixelUnitY);
                if kx~=ky, return; end
                x = str2double(string(b.PixelSize.width))*fx;
                y = str2double(string(b.PixelSize.height))*fy;
                if kx==1
                    c = msl.Calibration.make(x/1e-9,y/1e-9,'nm');
                else
                    c = msl.Calibration.make(x/1e9,y/1e9,'1/nm');
                end
                c.source = 'metadata';
            catch
                % Missing, inconsistent and zero scales are explicitly uncalibrated.
            end
        end
        function c = convert(c,unit)
            [a,k] = msl.Calibration.scale(c.unit);
            [b,j,u] = msl.Calibration.scale(unit);
            if k~=j, error('msl:Dimension','Real and reciprocal units require separate calibration.'); end
            c.x = c.x*(a/b); c.y = c.y*(a/b); c.unit = u;
        end
        function c = twoPoint(points,known,unit,ratio)
            % A single reference fixes the scale only if y/x is known.
            if nargin<4, ratio = 1; end
            validateattributes(points,{'numeric'},{'size',[2 2],'real','finite'});
            validateattributes(known,{'numeric'},{'scalar','real','finite','positive'});
            validateattributes(ratio,{'numeric'},{'scalar','real','finite','positive'});
            delta = diff(double(points),1,1);
            n = hypot(delta(1),delta(2)*double(ratio));
            if n==0, error('msl:Points','Select two distinct points.'); end
            x = double(known)/n;
            c = msl.Calibration.make(x,x*double(ratio),unit);
            c.source = 'two-point';
            c.reference = struct('xy',double(points),'distance',double(known), ...
                'unit',c.unit,'yOverX',double(ratio));
        end
        function [len,u] = distance(c,points)
            delta = diff(double(points),1,1);
            u = c.unit;
            if strcmp(u,'px')
                len = hypot(delta(1),delta(2));
            else
                len = hypot(delta(1)*c.x,delta(2)*c.y);
            end
        end
    end
end
